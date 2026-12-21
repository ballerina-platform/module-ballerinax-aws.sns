// Copyright (c) 2026 WSO2 LLC. (http://www.wso2.org) All Rights Reserved.
//
// WSO2 LLC. licenses this file to you under the Apache License,
// Version 2.0 (the "License"); you may not use this file except
// in compliance with the License.
// You may obtain a copy of the License at
//
// http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing,
// software distributed under the License is distributed on an
// "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY
// KIND, either express or implied.  See the License for the
// specific language governing permissions and limitations
// under the License.

import ballerina/http;
import ballerina/jballerina.java;

// W3C trace context keys, in the order they are added to a message. Without `traceparent` the others mean nothing,
// so it goes first and the others only follow it.
const TRACEPARENT = "traceparent";
final string[] & readonly TRACE_CONTEXT_KEYS = [TRACEPARENT, "tracestate", "baggage"];

// An Amazon SQS subscriber with raw message delivery gets at most ten attributes, so the trace context is never the
// eleventh
const MAX_MESSAGE_ATTRIBUTES = 10;

// Amazon SNS counts the body and every attribute's name, type and value against the message size limit, and the
// sum over all messages against the limit of a batch. The default of both is 256 KiB; a topic can raise it, which
// the connector cannot see, so the trace context is only added within the default.
const MAX_MESSAGE_BYTES = 262144;
const STRING_DATA_TYPE = "String";

// Event-scoped span tags (never metric tags)
const TAG_EVENT_ID = "event.id";
const TAG_EVENT_SIZE = "event.size";
const TAG_EVENT_KEY = "event.key";
const TAG_EVENT_POSITION = "event.position";
const TAG_EVENT_BATCH_SIZE = "event.batch_size";

const PARAMETER_TOPIC_ARN = "TopicArn";
const PARAMETER_TARGET_ARN = "TargetArn";
const PARAMETER_PHONE_NUMBER = "PhoneNumber";

const MAX_CAUSE_DEPTH = 10;

# Returns the attributes of a message with the trace context of the publish call added. Attributes the application
# set win: if it set `traceparent` itself, no key of the trace context is added. A key is left out when the message
# would have more than ten attributes or grow past the default size limit; without room for `traceparent`, nothing
# is added. The application's map is not changed.
#
# + attributes - The attributes the application set
# + traceContext - The trace context of the publish call, empty when it is not traced
# + messageBytes - The size of the message body, in bytes
# + return - The attributes to send
isolated function withTraceContext(map<MessageAttributeValue>? attributes, map<string> traceContext,
        int messageBytes = 0) returns map<MessageAttributeValue>? {
    if traceContext.length() == 0 || (attributes is map<MessageAttributeValue> && attributes.hasKey(TRACEPARENT)) {
        return attributes;
    }
    map<MessageAttributeValue> merged = {};
    if attributes is map<MessageAttributeValue> {
        foreach [string, MessageAttributeValue] [key, value] in attributes.entries() {
            merged[key] = value;
        }
    }
    int size = messageBytes + attributesSize(attributes);
    foreach string key in TRACE_CONTEXT_KEYS {
        string? value = traceContext[key];
        if value is () || value == "" || merged.hasKey(key) {
            continue;
        }
        int added = traceAttributeSize(key, value);
        if merged.length() >= MAX_MESSAGE_ATTRIBUTES || size + added > MAX_MESSAGE_BYTES {
            if key == TRACEPARENT {
                return attributes;
            }
            continue;
        }
        merged[key] = value;
        size += added;
    }
    return merged.length() == 0 ? attributes : merged;
}

# Returns the trace context to add to every message of a batch: all of it when the whole batch stays within the
# default size limit with it, `traceparent` alone when only that fits, and nothing otherwise. A message whose
# structure is JSON gets none, as Amazon SNS does not deliver its attributes.
#
# + entries - The messages of the batch
# + traceContext - The trace context of the publishBatch call, empty when it is not traced
# + return - The trace context to add to each message of the batch
isolated function batchTraceContext(PublishBatchRequestEntry[] entries, map<string> traceContext)
        returns map<string> {
    if traceContext.length() == 0 {
        return traceContext;
    }
    int batchBytes = 0;
    foreach PublishBatchRequestEntry entry in entries {
        Message message = entry.message;
        int bodyBytes;
        if message is string {
            bodyBytes = messageSize(message);
        } else {
            // Measured as sent: setPublishBatchEntries removes the subject before it serializes the body. A copy is
            // measured, so the application's record is not changed here.
            MessageRecord body = message.clone();
            if body.hasKey("subject") {
                _ = body.remove("subject");
            }
            bodyBytes = messageSize(mapMessageRecordToJson(body).toJsonString());
        }
        batchBytes += attributesSize(entry.attributes) + bodyBytes;
    }
    if batchBytes + batchInjectionBytes(entries, traceContext) <= MAX_MESSAGE_BYTES {
        return traceContext;
    }
    string? traceparent = traceContext[TRACEPARENT];
    if traceparent is string {
        map<string> traceparentOnly = {[TRACEPARENT]: traceparent};
        if batchBytes + batchInjectionBytes(entries, traceparentOnly) <= MAX_MESSAGE_BYTES {
            return traceparentOnly;
        }
    }
    return {};
}

// The bytes the trace context adds to the batch: for each message, what withTraceContext adds to it, so the
// application's own traceparent, the attribute count and the size of each message are applied as they will be.
// A JSON message gets nothing.
isolated function batchInjectionBytes(PublishBatchRequestEntry[] entries, map<string> traceContext) returns int {
    int added = 0;
    foreach PublishBatchRequestEntry entry in entries {
        Message message = entry.message;
        if message is string {
            map<MessageAttributeValue>? attributes = entry.attributes;
            added += attributesSize(withTraceContext(attributes, traceContext, messageSize(message)))
                - attributesSize(attributes);
        }
    }
    return added;
}

isolated function traceAttributeSize(string name, string value) returns int =>
    name.toBytes().length() + STRING_DATA_TYPE.length() + value.toBytes().length();

// The size Amazon SNS counts for the attributes: each one's name, data type and value, as setMessageAttributes
// sends them
isolated function attributesSize(map<MessageAttributeValue>? attributes) returns int {
    if attributes is () {
        return 0;
    }
    int size = 0;
    foreach [string, MessageAttributeValue] [name, value] in attributes.entries() {
        size += name.toBytes().length();
        if value is int|float|decimal {
            size += "Number".length() + value.toString().length();
        } else if value is byte[] {
            size += "Binary".length() + value.length();
        } else if value is StringArrayElement[] {
            size += "String.Array".length() + value.toString().toBytes().length();
        } else {
            size += STRING_DATA_TYPE.length() + value.toBytes().length();
        }
    }
    return size;
}

# Tells whether an error says that the service could not be reached, as opposed to an answer from it: the
# connection could not be made or secured, broke while the request was sent or before an answer arrived, no
# answer came in time, or the circuit breaker is open. An error building the request, or one reading the body of
# an answer that did arrive, says nothing about the link.
#
# + err - The error of a call
# + return - `true` when the connection to the service failed
isolated function isConnectionFailure(error err) returns boolean {
    error? cause = err;
    int depth = 0;
    while cause is error && depth < MAX_CAUSE_DEPTH {
        if cause is http:ClientConnectorError|http:SslError|http:IdleTimeoutError
                |http:WritingOutboundRequestHeadersError|http:WritingOutboundRequestBodyError
                |http:ReadingInboundResponseHeadersError|http:UpstreamServiceUnavailableError {
            return true;
        }
        cause = cause.cause();
        depth += 1;
    }
    return false;
}

isolated function messageSize(string? message) returns int => message is string ? message.toBytes().length() : 0;

isolated function targetParameter(TargetType targetType) returns string {
    if targetType == TOPIC {
        return PARAMETER_TOPIC_ARN;
    }
    return targetType == ARN ? PARAMETER_TARGET_ARN : PARAMETER_PHONE_NUMBER;
}

# Records the outcome of a `publish` call.
#
# + snsClient - The client that published
# + target - The topic ARN, target ARN or phone number published to
# + targetType - The type of the target
# + parameters - The request parameters that were built
# + response - The result of the call
isolated function observePublished(Client snsClient, string target, TargetType targetType,
        map<string> parameters, PublishMessageResponse|Error response) {
    if !isObservabilityEnabled() {
        return;
    }
    map<string> spanTags = {};
    string? message = parameters["Message"];
    int size = messageSize(message);
    if message is string {
        spanTags[TAG_EVENT_SIZE] = size.toString();
    }
    string? groupId = parameters["MessageGroupId"];
    if groupId is string {
        spanTags[TAG_EVENT_KEY] = groupId;
    }
    if response is Error {
        published(snsClient, targetParameter(targetType), target, 0, 1, 0, spanTags);
        return;
    }
    spanTags[TAG_EVENT_ID] = response.messageId;
    string? sequenceNumber = response.sequenceNumber;
    if sequenceNumber is string {
        spanTags[TAG_EVENT_POSITION] = sequenceNumber;
    }
    published(snsClient, targetParameter(targetType), target, 1, 0, size, spanTags);
}

# Records the outcome of a `publishBatch` call: each message counts as published or failed on its own.
#
# + snsClient - The client that published
# + topicArn - The topic published to
# + count - The number of messages in the batch
# + parameters - The request parameters that were built
# + response - The result of the call
isolated function observeBatchPublished(Client snsClient, string topicArn, int count, map<string> parameters,
        PublishBatchResponse|Error response) {
    if !isObservabilityEnabled() {
        return;
    }
    map<string> spanTags = {[TAG_EVENT_BATCH_SIZE]: count.toString()};
    if response is Error {
        published(snsClient, PARAMETER_TOPIC_ARN, topicArn, 0, count, 0, spanTags);
        return;
    }
    map<int> sizes = {};
    foreach int i in 1 ... count {
        string prefix = string `PublishBatchRequestEntries.member.${i}.`;
        string? id = parameters[prefix + "Id"];
        if id is string {
            sizes[id] = messageSize(parameters[prefix + "Message"]);
        }
    }
    int bytes = 0;
    foreach PublishBatchResultEntry entry in response.successful {
        bytes += sizes[entry.id] ?: 0;
    }
    published(snsClient, PARAMETER_TOPIC_ARN, topicArn, response.successful.length(), response.failed.length(),
        bytes, spanTags);
}

isolated function attachObserver(Client snsClient, string endpointUrl) = @java:Method {
    'class: "io.ballerina.lib.aws.sns.observability.SnsObservability",
    name: "attach"
} external;

isolated function isObservabilityEnabled() returns boolean = @java:Method {
    'class: "io.ballerina.lib.aws.sns.observability.SnsObservability"
} external;

isolated function observeCall(Client snsClient, map<string> parameters) = @java:Method {
    'class: "io.ballerina.lib.aws.sns.observability.SnsObservability"
} external;

isolated function traceContext() returns map<string> = @java:Method {
    'class: "io.ballerina.lib.aws.sns.observability.SnsObservability"
} external;

isolated function published(Client snsClient, string targetParameter, string target, int succeeded, int failed,
        int bytes, map<string> spanTags) = @java:Method {
    'class: "io.ballerina.lib.aws.sns.observability.SnsObservability"
} external;

isolated function observeLink(Client snsClient, boolean up) = @java:Method {
    'class: "io.ballerina.lib.aws.sns.observability.SnsObservability"
} external;

isolated function observeClosed(Client snsClient) = @java:Method {
    'class: "io.ballerina.lib.aws.sns.observability.SnsObservability"
} external;
