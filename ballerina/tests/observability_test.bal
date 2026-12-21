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
import ballerina/lang.runtime;
import ballerina/observe;
import ballerina/observe.mockextension;
import ballerina/test;

// The observability tests run against a mock Amazon SNS endpoint in this test module, so they need no AWS account.
const OBS_GROUP = "observability";
// The mock tracer cannot return spans in a GraalVM native image; this group is left out there
const OBS_SPAN_GROUP = "observability-spans";

const OBS_MOCK_PORT = 9590;
// Nothing listens on this port, so every call to it fails to connect
const OBS_UNREACHABLE_PORT = 9591;
// The same mock endpoint on a port of its own, so the link test has a links_active series no other test moves
const OBS_LINK_PORT = 9592;
const OBS_SERVER_ADDRESS = "localhost";
const OBS_ACCOUNT = "123456789012";

const OBS_TOPIC = "obs-topic";
const OBS_BATCH_TOPIC = "obs-batch-topic";
const OBS_PARTIAL_TOPIC = "obs-partial-topic";
const OBS_REJECTED_TOPIC = "obs-rejected-topic";
const OBS_FIFO_TOPIC = "obs-topic.fifo";
const OBS_UNREACHABLE_TOPIC = "obs-unreachable-topic";
const OBS_CREATED_TOPIC = "obs-created-topic";
const OBS_CLOSED_TOPIC = "obs-closed-topic";
// The mock answers a publish to this topic only after the link test's client has timed out
const OBS_SLOW_TOPIC = "obs-slow-topic";
const OBS_LINK_TOPIC = "obs-link-topic";
const decimal OBS_SLOW_SECONDS = 3;
const decimal OBS_LINK_TIMEOUT_SECONDS = 1;
const OBS_PHONE_NUMBER = "+94771234567";
const OBS_PAYLOAD = "hello";

// The tag keys of each event_* metric the connector emits
final readonly & map<string[]> OBS_ALLOWED_TAG_KEYS = {
    "event_total": ["module", "protocol", "type", "server.address", "server.port", "destination.template",
        "destination.kind", "consumer.group", "destination.partition", "event.stage", "event.outcome",
        "event.outcome_reason", "handler.name", "event.type", "event.backfill"],
    "event_bytes_transferred_total": ["module", "protocol", "type", "server.address", "server.port",
        "destination.template", "destination.kind", "direction"],
    "event_links_active": ["module", "protocol", "type", "server.address", "server.port", "destination.template",
        "link.kind"]
};

// Tags whose values are unbounded: spans only
final readonly & string[] OBS_EVENT_SCOPED_TAGS = ["event.id", "event.position", "event.size", "event.key",
    "destination.name", "event.batch_size"];

isolated function obsTopicArn(string name) returns string => string `arn:aws:sns:us-east-1:${OBS_ACCOUNT}:${name}`;

isolated function obsConfig(int port) returns ConnectionConfig => {
    auth: {
        accessKeyId: "obs-access-key-id",
        secretAccessKey: "obs-secret-access-key"
    },
    region: "us-east-1",
    endpoint: {customEndpoint: string `http://${OBS_SERVER_ADDRESS}:${port}`}
};

final Client obsClient = check new (obsConfig(OBS_MOCK_PORT));
final Client obsUnreachableClient = check new (obsConfig(OBS_UNREACHABLE_PORT));

// The request parameters of every call the mock endpoint received
isolated map<string>[] obsRequests = [];

service / on new http:Listener(OBS_MOCK_PORT), new http:Listener(OBS_LINK_PORT) {
    isolated resource function post .(http:Request request) returns http:Response|error {
        map<string> parameters = check request.getFormParams();
        lock {
            obsRequests.push(parameters.clone());
        }
        if parameters["TopicArn"] == obsTopicArn(OBS_SLOW_TOPIC) {
            runtime:sleep(OBS_SLOW_SECONDS);
        }
        return obsAnswer(parameters);
    }
}

// Answers like Amazon SNS: the rejected topic does not exist, and the first message of a batch to the partial topic
// is refused
isolated function obsAnswer(map<string> parameters) returns http:Response {
    http:Response response = new;
    string action = parameters["Action"] ?: "";
    string topicArn = parameters["TopicArn"] ?: "";
    if topicArn == obsTopicArn(OBS_REJECTED_TOPIC) {
        response.statusCode = http:STATUS_NOT_FOUND;
        response.setJsonPayload({"Error": {"Type": "Sender", "Code": "NotFound", "Message": "Topic does not exist"}});
        return response;
    }
    match action {
        "Publish" => {
            response.setJsonPayload({"PublishResponse": {"PublishResult": {"MessageId": "obs-message-id"}}});
        }
        "PublishBatch" => {
            json[] successful = [];
            json[] failed = [];
            foreach int i in 1 ... 10 {
                string? id = parameters[string `PublishBatchRequestEntries.member.${i}.Id`];
                if id is () {
                    break;
                }
                if topicArn == obsTopicArn(OBS_PARTIAL_TOPIC) && i == 1 {
                    failed.push({"Code": "InvalidParameter", "Id": id, "SenderFault": true, "Message": "Invalid"});
                } else {
                    successful.push({"Id": id, "MessageId": string `obs-message-id-${i}`});
                }
            }
            response.setJsonPayload({
                "PublishBatchResponse": {"PublishBatchResult": {"Successful": successful, "Failed": failed}}
            });
        }
        "ListTopics" => {
            response.setJsonPayload({
                "ListTopicsResponse": {"ListTopicsResult": {"Topics": [{"TopicArn": obsTopicArn(OBS_TOPIC)}]}}
            });
        }
        "CreateTopic" => {
            response.setJsonPayload({
                "CreateTopicResponse": {"CreateTopicResult": {"TopicArn": obsTopicArn(parameters["Name"] ?: "")}}
            });
        }
        _ => {
            response.statusCode = http:STATUS_BAD_REQUEST;
            response.setJsonPayload({"Error": {"Type": "Sender", "Code": "InvalidAction", "Message": action}});
        }
    }
    return response;
}

// The requests the mock endpoint received for one action and topic
isolated function obsRequestsOf(string action, string topicArn) returns map<string>[] {
    lock {
        return obsRequests.filter(parameters => parameters["Action"] == action && parameters["TopicArn"] == topicArn)
            .clone();
    }
}

// The names and values of the message attributes of a request, by the prefix of the message
isolated function obsAttributesOf(map<string> parameters, string prefix = "") returns map<string> {
    map<string> attributes = {};
    foreach int i in 1 ... 20 {
        string entry = string `${prefix}MessageAttributes.entry.${i}.`;
        string? name = parameters[entry + "Name"];
        if name is () {
            break;
        }
        attributes[name] = parameters[entry + "Value.StringValue"] ?: "";
    }
    return attributes;
}

isolated function obsMetricValue(string name, map<string> tags) returns int {
    float total = 0;
    foreach observe:Metric metric in observe:getAllMetrics() {
        if metric.name != name || !obsHasTags(metric.tags, tags) {
            continue;
        }
        int|float value = metric.value;
        total += value is int ? <float>value : value;
    }
    return <int>total;
}

isolated function obsHasMetric(string name, map<string> tags) returns boolean {
    foreach observe:Metric metric in observe:getAllMetrics() {
        if metric.name == name && obsHasTags(metric.tags, tags) {
            return true;
        }
    }
    return false;
}

isolated function obsHasTags(map<string> actual, map<string> expected) returns boolean {
    foreach [string, string] [key, value] in expected.entries() {
        if actual[key] != value {
            return false;
        }
    }
    return true;
}

// The event_total count of the messages published to a destination with one outcome
isolated function obsPublished(string template, string outcome, int port = OBS_MOCK_PORT,
        string kind = "topic") returns int => obsMetricValue("event_total", {
    "module": "aws.sns",
    "protocol": "http",
    "type": "client",
    "server.address": OBS_SERVER_ADDRESS,
    "server.port": port.toString(),
    "destination.template": template,
    "destination.kind": kind,
    "consumer.group": "none",
    "destination.partition": "none",
    "event.stage": "published",
    "event.outcome": outcome,
    "event.outcome_reason": "none",
    "handler.name": "none",
    "event.type": "message",
    "event.backfill": "none"
});

isolated function obsBytes(string template) returns int => obsMetricValue("event_bytes_transferred_total", {
    "module": "aws.sns",
    "server.port": OBS_MOCK_PORT.toString(),
    "destination.template": template,
    "direction": "outbound"
});

isolated function obsLinksActive(int port) returns int => obsMetricValue("event_links_active", {
    "module": "aws.sns",
    "protocol": "http",
    "type": "client",
    "server.address": OBS_SERVER_ADDRESS,
    "server.port": port.toString(),
    "destination.template": "none",
    "link.kind": "connection"
});

// The calls a test function makes are spans of the default service
function obsSpansOf(string action, map<string> tags) returns mockextension:Span[] =>
    mockextension:getFinishedSpans("Ballerina").filter(span =>
        span.operationName == "ballerinax/aws.sns/Client:" + action && obsHasTags(span.tags, tags));

@test:Config {groups: [OBS_GROUP]}
function testObservedPublish() returns error? {
    foreach int i in 0 ..< 3 {
        PublishMessageResponse response = check obsClient->publish(obsTopicArn(OBS_TOPIC), OBS_PAYLOAD);
        test:assertEquals(response.messageId, "obs-message-id");
    }
    test:assertEquals(obsPublished(OBS_TOPIC, "success"), 3);
    test:assertEquals(obsPublished(OBS_TOPIC, "failure"), 0);
    test:assertEquals(obsBytes(OBS_TOPIC), 3 * OBS_PAYLOAD.length());

    // The attributes the application set reach Amazon SNS unchanged
    _ = check obsClient->publish(obsTopicArn(OBS_TOPIC), OBS_PAYLOAD, attributes = {"origin": "obs-test"});
    map<string>[] requests = obsRequestsOf("Publish", obsTopicArn(OBS_TOPIC));
    test:assertEquals(requests.length(), 4);
    test:assertEquals(obsAttributesOf(requests[3])["origin"], "obs-test");
    test:assertEquals(obsPublished(OBS_TOPIC, "success"), 4);
}

@test:Config {groups: [OBS_GROUP]}
function testObservedPublishBatch() returns error? {
    PublishBatchRequestEntry[] entries = [
        {id: "a", message: "one"},
        {id: "b", message: "three"},
        {message: "seven"}
    ];
    PublishBatchResponse response = check obsClient->publishBatch(obsTopicArn(OBS_BATCH_TOPIC), entries);
    test:assertEquals(response.successful.length(), 3);
    test:assertEquals(obsPublished(OBS_BATCH_TOPIC, "success"), 3);
    test:assertEquals(obsBytes(OBS_BATCH_TOPIC), "onethreeseven".length());

    // Each message counts on its own: the refused one is a failure, and only the accepted ones count bytes
    response = check obsClient->publishBatch(obsTopicArn(OBS_PARTIAL_TOPIC), entries);
    test:assertEquals(response.failed.length(), 1);
    test:assertEquals(obsPublished(OBS_PARTIAL_TOPIC, "success"), 2);
    test:assertEquals(obsPublished(OBS_PARTIAL_TOPIC, "failure"), 1);
    test:assertEquals(obsBytes(OBS_PARTIAL_TOPIC), "threeseven".length());
}

@test:Config {groups: [OBS_GROUP]}
function testObservedPublishFailure() returns error? {
    // A client of its own, whose link is not up yet, so the gauge moves only because of the calls below
    int linksBefore = obsLinksActive(OBS_MOCK_PORT);
    Client rejectedClient = check new (obsConfig(OBS_MOCK_PORT));
    PublishMessageResponse|Error response = rejectedClient->publish(obsTopicArn(OBS_REJECTED_TOPIC), OBS_PAYLOAD);
    test:assertTrue(response is OperationError);
    PublishBatchResponse|Error batchResponse = rejectedClient->publishBatch(obsTopicArn(OBS_REJECTED_TOPIC),
        [{message: "one"}, {message: "two"}]);
    test:assertTrue(batchResponse is OperationError);
    test:assertEquals(obsPublished(OBS_REJECTED_TOPIC, "failure"), 3);
    test:assertEquals(obsPublished(OBS_REJECTED_TOPIC, "success"), 0);
    test:assertFalse(obsHasMetric("event_bytes_transferred_total", {"destination.template": OBS_REJECTED_TOPIC}));
    // Amazon SNS answered, an error included, so the link is up: counted once, not once per call
    test:assertEquals(obsLinksActive(OBS_MOCK_PORT), linksBefore + 1);
    check rejectedClient.close();
    test:assertEquals(obsLinksActive(OBS_MOCK_PORT), linksBefore);

    // A message refused before it is sent is a failure too
    response = obsClient->publish(obsTopicArn(OBS_FIFO_TOPIC), OBS_PAYLOAD);
    test:assertTrue(response is Error);
    test:assertEquals(obsPublished(OBS_FIFO_TOPIC, "failure"), 1);
    test:assertEquals(obsRequestsOf("Publish", obsTopicArn(OBS_FIFO_TOPIC)).length(), 0);
}

@test:Config {groups: [OBS_GROUP]}
function testObservedUnreachableEndpoint() returns error? {
    PublishMessageResponse|Error response = obsUnreachableClient->publish(obsTopicArn(OBS_UNREACHABLE_TOPIC),
        OBS_PAYLOAD);
    test:assertTrue(response is Error);
    test:assertEquals(obsPublished(OBS_UNREACHABLE_TOPIC, "failure", OBS_UNREACHABLE_PORT), 1);
    // The series is registered at 0 when the client is created and never goes up
    test:assertTrue(obsHasMetric("event_links_active", {"server.port": OBS_UNREACHABLE_PORT.toString()}));
    test:assertEquals(obsLinksActive(OBS_UNREACHABLE_PORT), 0);
}

@test:Config {groups: [OBS_GROUP]}
function testObservedLinkTransitions() returns error? {
    ConnectionConfig config = obsConfig(OBS_LINK_PORT);
    config.timeout = OBS_LINK_TIMEOUT_SECONDS;
    Client linkClient = check new (config);
    test:assertEquals(obsLinksActive(OBS_LINK_PORT), 0);

    // A page that a stream fetches is an answer from the service too
    string[] topics = check from string topicArn in linkClient->listTopics() select topicArn;
    test:assertEquals(topics, [obsTopicArn(OBS_TOPIC)]);
    test:assertEquals(obsLinksActive(OBS_LINK_PORT), 1);

    // No answer in time: the link is down
    PublishMessageResponse|Error response = linkClient->publish(obsTopicArn(OBS_SLOW_TOPIC), OBS_PAYLOAD);
    test:assertTrue(response is Error);
    test:assertEquals(obsLinksActive(OBS_LINK_PORT), 0);
    test:assertEquals(obsPublished(OBS_SLOW_TOPIC, "failure", OBS_LINK_PORT), 1);

    // The next answer brings it back, and close() takes it down for good
    _ = check linkClient->publish(obsTopicArn(OBS_LINK_TOPIC), OBS_PAYLOAD);
    test:assertEquals(obsLinksActive(OBS_LINK_PORT), 1);
    check linkClient.close();
    test:assertEquals(obsLinksActive(OBS_LINK_PORT), 0);
}

@test:Config {groups: [OBS_GROUP]}
function testObservedPhoneNumber() returns error? {
    _ = check obsClient->publish(OBS_PHONE_NUMBER, OBS_PAYLOAD, PHONE_NUMBER);
    test:assertEquals(obsPublished("phone_number", "success", kind = "phone_number"), 1);
    // A phone number never reaches a metric, and an SMS carries no trace context
    foreach observe:Metric metric in observe:getAllMetrics() {
        foreach string value in metric.tags {
            test:assertFalse(value.includes(OBS_PHONE_NUMBER), "phone number on " + metric.name);
        }
    }
    map<string>[] requests;
    lock {
        requests = obsRequests.filter(parameters => parameters["PhoneNumber"] == OBS_PHONE_NUMBER).clone();
    }
    test:assertEquals(requests.length(), 1);
    test:assertFalse(obsAttributesOf(requests[0]).hasKey(TRACEPARENT));
}

@test:Config {groups: [OBS_GROUP]}
function testObservedManagementCall() returns error? {
    string topicArn = check obsClient->createTopic(OBS_CREATED_TOPIC);
    test:assertEquals(topicArn, obsTopicArn(OBS_CREATED_TOPIC));
    // The runtime's own metrics of the call carry the connector's identity tags
    test:assertTrue(obsHasMetric("requests_total", {
        "module": "aws.sns",
        "protocol": "http",
        "type": "client",
        "destination.template": OBS_CREATED_TOPIC
    }), "requests_total of createTopic has no connector tags");
    foreach observe:Metric metric in observe:getAllMetrics() {
        if metric.name == "requests_total" && metric.tags["destination.template"] == OBS_CREATED_TOPIC {
            test:assertTrue(metric.tags.hasKey("host"), "no host tag on requests_total");
        }
    }
    // Management calls are not events
    test:assertFalse(obsHasMetric("event_total", {"destination.template": OBS_CREATED_TOPIC}));
}

@test:Config {groups: [OBS_GROUP], dependsOn: [testObservedPublish]}
function testObservedClose() returns error? {
    int linksBefore = obsLinksActive(OBS_MOCK_PORT);
    Client closingClient = check new (obsConfig(OBS_MOCK_PORT));
    test:assertEquals(obsLinksActive(OBS_MOCK_PORT), linksBefore);
    _ = check closingClient->publish(obsTopicArn(OBS_CLOSED_TOPIC), OBS_PAYLOAD);
    test:assertEquals(obsLinksActive(OBS_MOCK_PORT), linksBefore + 1);
    check closingClient.close();
    test:assertEquals(obsLinksActive(OBS_MOCK_PORT), linksBefore);
    // A closed client cannot sign a request any more: its publish fails and does not bring the link back
    PublishMessageResponse|Error response = closingClient->publish(obsTopicArn(OBS_CLOSED_TOPIC), OBS_PAYLOAD);
    test:assertTrue(response is GenerateRequestFailed);
    test:assertEquals(obsLinksActive(OBS_MOCK_PORT), linksBefore);
    test:assertEquals(obsPublished(OBS_CLOSED_TOPIC, "success"), 1);
    test:assertEquals(obsPublished(OBS_CLOSED_TOPIC, "failure"), 1);
}

@test:Config {groups: [OBS_GROUP, OBS_SPAN_GROUP], dependsOn: [testObservedPublish, testObservedPublishBatch,
    testObservedPublishFailure, testObservedPhoneNumber, testObservedManagementCall]}
function testObservedSpans() returns error? {
    map<string> serverTags = {
        "module": "aws.sns",
        "protocol": "http",
        "type": "client",
        "server.address": OBS_SERVER_ADDRESS,
        "server.port": OBS_MOCK_PORT.toString()
    };

    // Every publish span is tagged, not only the first
    mockextension:Span[] publishes = obsSpansOf("publish", {"destination.name": obsTopicArn(OBS_TOPIC)});
    test:assertEquals(publishes.length(), 4);
    foreach mockextension:Span span in publishes {
        test:assertTrue(obsHasTags(span.tags, serverTags), "server tags of " + span.tags.toString());
        test:assertEquals(span.tags["destination.template"], OBS_TOPIC);
        test:assertEquals(span.tags["destination.kind"], "topic");
        test:assertEquals(span.tags["event.type"], "message");
        test:assertEquals(span.tags["event.size"], OBS_PAYLOAD.length().toString());
        test:assertEquals(span.tags["event.id"], "obs-message-id");
    }

    mockextension:Span[] batches = obsSpansOf("publishBatch", {"destination.name": obsTopicArn(OBS_BATCH_TOPIC)});
    test:assertEquals(batches.length(), 1);
    test:assertTrue(obsHasTags(batches[0].tags, serverTags));
    test:assertEquals(batches[0].tags["event.batch_size"], "3");

    // A refused publish names its topic and has no message id
    mockextension:Span[] refused = obsSpansOf("publish", {"destination.name": obsTopicArn(OBS_REJECTED_TOPIC)});
    test:assertEquals(refused.length(), 1);
    test:assertFalse(refused[0].tags.hasKey("event.id"));

    // An SMS span has no destination name, and no tag holds the phone number
    mockextension:Span[] sms = obsSpansOf("publish", {"destination.kind": "phone_number"});
    test:assertEquals(sms.length(), 1);
    test:assertEquals(sms[0].tags["destination.template"], "phone_number");
    test:assertFalse(sms[0].tags.hasKey("destination.name"));
    foreach mockextension:Span span in mockextension:getFinishedSpans("Ballerina") {
        foreach string value in span.tags {
            test:assertFalse(value.includes(OBS_PHONE_NUMBER), "phone number on " + span.operationName);
        }
    }

    // A management call is tagged with what it works on
    mockextension:Span[] creates = obsSpansOf("createTopic", {"destination.template": OBS_CREATED_TOPIC});
    test:assertEquals(creates.length(), 1);
    test:assertTrue(obsHasTags(creates[0].tags, serverTags));
    test:assertEquals(creates[0].tags["destination.kind"], "topic");

    // The mock tracer propagates no trace context, so a traced publish adds no attribute here: a span without a
    // context to propagate changes nothing in the message. Injection itself is covered by testWithTraceContext.
    foreach map<string> parameters in obsRequestsOf("Publish", obsTopicArn(OBS_TOPIC)) {
        test:assertFalse(obsAttributesOf(parameters).hasKey(TRACEPARENT));
    }
}

@test:Config {groups: [OBS_GROUP], dependsOn: [testObservedPublish, testObservedPublishBatch,
    testObservedPublishFailure, testObservedUnreachableEndpoint, testObservedPhoneNumber, testObservedClose]}
function testEventMetricsCarryOnlyDesignTags() {
    int checked = 0;
    foreach observe:Metric metric in observe:getAllMetrics() {
        if !metric.name.startsWith("event_") || metric.tags["module"] != "aws.sns" {
            continue;
        }
        string[]? allowed = OBS_ALLOWED_TAG_KEYS[metric.name];
        if allowed is () {
            test:assertFail("unexpected metric " + metric.name);
        }
        test:assertEquals(metric.tags.keys().sort(), allowed.clone().sort(), "tags of " + metric.name);
        foreach string key in OBS_EVENT_SCOPED_TAGS {
            test:assertFalse(metric.tags.hasKey(key), key + " on " + metric.name);
        }
        checked += 1;
    }
    test:assertTrue(checked > 0);
}

@test:Config {groups: [OBS_GROUP]}
function testWithTraceContext() {
    map<string> traceContext = {
        "traceparent": "00-0af7651916cd43dd8448eb211c80319c-b7ad6b7169203331-01",
        "tracestate": "vendor=value",
        "baggage": ""
    };
    // Nothing to add
    test:assertEquals(withTraceContext((), {}), ());
    map<MessageAttributeValue> attributes = {"origin": "obs-test"};
    test:assertTrue(withTraceContext(attributes, {}) === attributes);

    // Added to new attributes, without the empty baggage
    test:assertEquals(withTraceContext((), traceContext), {
        "traceparent": "00-0af7651916cd43dd8448eb211c80319c-b7ad6b7169203331-01",
        "tracestate": "vendor=value"
    });

    // The application's attributes are kept, and its map is not changed
    map<MessageAttributeValue>? merged = withTraceContext(attributes, traceContext);
    test:assertEquals(merged, {
        "origin": "obs-test",
        "traceparent": "00-0af7651916cd43dd8448eb211c80319c-b7ad6b7169203331-01",
        "tracestate": "vendor=value"
    });
    test:assertEquals(attributes, {"origin": "obs-test"});

    // A traceparent the application set wins, and nothing of the trace context is mixed in with it
    map<MessageAttributeValue> own = {"traceparent": "00-11111111111111111111111111111111-2222222222222222-01"};
    test:assertTrue(withTraceContext(own, traceContext) === own);

    // A message never gets more than ten attributes
    map<MessageAttributeValue> nine = {};
    foreach int i in 1 ... 9 {
        nine[string `key${i}`] = i;
    }
    map<MessageAttributeValue>? limited = withTraceContext(nine, traceContext);
    test:assertTrue(limited is map<MessageAttributeValue>);
    if limited is map<MessageAttributeValue> {
        test:assertEquals(limited.length(), 10);
        test:assertTrue(limited.hasKey("traceparent"));
        test:assertFalse(limited.hasKey("tracestate"));
    }
    map<MessageAttributeValue> ten = nine.clone();
    ten["key10"] = 10;
    test:assertEquals(withTraceContext(ten, traceContext), ten);
}

const OBS_TRACEPARENT = "00-0af7651916cd43dd8448eb211c80319c-b7ad6b7169203331-01";

// A string of the given number of ASCII characters, built by doubling
isolated function obsText(int length) returns string {
    string text = "x";
    while text.length() < length {
        text += text;
    }
    return text.substring(0, length);
}

@test:Config {groups: [OBS_GROUP]}
function testTraceContextSizeLimit() {
    map<string> traceContext = {"traceparent": OBS_TRACEPARENT, "tracestate": "vendor=value"};
    int traceparentBytes = traceAttributeSize(TRACEPARENT, OBS_TRACEPARENT);
    test:assertEquals(traceparentBytes, "traceparent".length() + "String".length() + OBS_TRACEPARENT.length());

    // Room for traceparent and nothing more
    test:assertEquals(withTraceContext((), traceContext, MAX_MESSAGE_BYTES - traceparentBytes),
        {"traceparent": OBS_TRACEPARENT});
    // No room for traceparent: nothing is added, so the message is sent as the application built it
    test:assertEquals(withTraceContext((), traceContext, MAX_MESSAGE_BYTES - traceparentBytes + 1), ());
    // The application's attributes count against the limit too
    map<MessageAttributeValue> attributes = {"origin": obsText(100)};
    test:assertTrue(withTraceContext(attributes, traceContext, MAX_MESSAGE_BYTES - traceparentBytes - 100) ===
        attributes);
    test:assertEquals(withTraceContext(attributes, traceContext, MAX_MESSAGE_BYTES - traceparentBytes
        - attributesSize(attributes)), {"origin": obsText(100), "traceparent": OBS_TRACEPARENT});
}

@test:Config {groups: [OBS_GROUP]}
function testAttributesSize() {
    byte[] blob = [1, 2, 3];
    test:assertEquals(attributesSize(()), 0);
    test:assertEquals(attributesSize({"s": "ab"}), 1 + "String".length() + 2);
    test:assertEquals(attributesSize({"n": 12}), 1 + "Number".length() + 2);
    test:assertEquals(attributesSize({"b": blob}), 1 + "Binary".length() + 3);
    StringArrayElement[] elements = ["x"];
    test:assertEquals(attributesSize({"a": elements}), 1 + "String.Array".length() + elements.toString().length());
}

@test:Config {groups: [OBS_GROUP]}
function testBatchTraceContext() {
    map<string> traceContext = {"traceparent": OBS_TRACEPARENT, "tracestate": "vendor=value"};
    test:assertEquals(batchTraceContext([{message: "one"}], {}), {});
    test:assertEquals(batchTraceContext([{message: "one"}, {message: "two"}], traceContext), traceContext);

    // The whole batch counts: two messages that each fit leave room only for traceparent on both
    int traceparentBytes = traceAttributeSize(TRACEPARENT, OBS_TRACEPARENT);
    int half = MAX_MESSAGE_BYTES / 2 - traceparentBytes;
    test:assertEquals(batchTraceContext([{message: obsText(half)}, {message: obsText(half)}], traceContext),
        {"traceparent": OBS_TRACEPARENT});
    test:assertEquals(batchTraceContext([{message: obsText(half + 1)}, {message: obsText(half)}], traceContext),
        {});

    // A message whose own traceparent wins gets none either: with only the other one taking it, the batch fits
    map<string> traceparentOnly = {"traceparent": OBS_TRACEPARENT};
    map<MessageAttributeValue> own = {"traceparent": OBS_TRACEPARENT};
    PublishBatchRequestEntry[] withOwn = [
        {message: "x", attributes: own},
        {message: obsText(MAX_MESSAGE_BYTES - 1 - 2 * traceparentBytes)}
    ];
    test:assertEquals(batchTraceContext(withOwn, traceparentOnly), traceparentOnly);

    // A message with nine attributes takes traceparent only, so the batch needs room for one tracestate, not two
    map<MessageAttributeValue> nine = {};
    foreach int i in 1 ... 9 {
        nine[string `key${i}`] = i;
    }
    int tracestateBytes = traceAttributeSize("tracestate", "vendor=value");
    PublishBatchRequestEntry[] withNine = [
        {message: "x", attributes: nine},
        {message: obsText(MAX_MESSAGE_BYTES - 1 - attributesSize(nine) - 2 * traceparentBytes - tracestateBytes)}
    ];
    test:assertEquals(batchTraceContext(withNine, traceContext), traceContext);

    // The subject of a JSON message is not part of its body as sent, so it takes no room, and the record keeps it
    MessageRecord withSubject = {default: "d", subject: obsText(1000)};
    int jsonBytes = messageSize(mapMessageRecordToJson({default: "d"}).toJsonString());
    int allTraceBytes = traceparentBytes + tracestateBytes;
    PublishBatchRequestEntry[] subjectBatch = [
        {message: withSubject},
        {message: obsText(MAX_MESSAGE_BYTES - jsonBytes - allTraceBytes)}
    ];
    test:assertEquals(batchTraceContext(subjectBatch, traceContext), traceContext);
    test:assertEquals(withSubject.subject, obsText(1000));

    // A JSON message gets no trace context, so it needs no room for one
    PublishBatchRequestEntry[] mixed = [{message: obsText(half)}, {message: {default: obsText(half)}}];
    test:assertEquals(batchTraceContext(mixed, traceContext), traceContext);
}

@test:Config {groups: [OBS_GROUP]}
function testJsonMessageGetsNoTraceContext() returns error? {
    map<string> parameters = {};
    MessageRecord message = {default: "json message"};
    check setPublishBatchEntries(parameters, [{message: "text message"}, {message}],
        {"traceparent": OBS_TRACEPARENT});
    test:assertEquals(obsAttributesOf(parameters, "PublishBatchRequestEntries.member.1."),
        {"traceparent": OBS_TRACEPARENT});
    test:assertEquals(obsAttributesOf(parameters, "PublishBatchRequestEntries.member.2."), {});
}

@test:Config {groups: [OBS_GROUP]}
function testIsConnectionFailure() {
    test:assertFalse(isConnectionFailure(error Error("not a connection failure")));
    test:assertFalse(isConnectionFailure(error OperationError("Topic does not exist")));
    test:assertTrue(isConnectionFailure(error http:ClientConnectorError("Connection refused")));
    test:assertTrue(isConnectionFailure(error Error("wrapped",
        error http:ClientConnectorError("Connection refused"))));
    test:assertTrue(isConnectionFailure(error http:UpstreamServiceUnavailableError("circuit open")));
    test:assertTrue(isConnectionFailure(error http:IdleTimeoutError("Idle timeout triggered")));
    test:assertTrue(isConnectionFailure(error http:SslError("SSL handshake failed")));
    test:assertTrue(isConnectionFailure(error http:WritingOutboundRequestHeadersError("Connection reset")));
    test:assertTrue(isConnectionFailure(error http:WritingOutboundRequestBodyError("Connection reset")));
    test:assertTrue(isConnectionFailure(error http:ReadingInboundResponseHeadersError("Connection closed")));
    // Building the request, or reading the body of an answer that arrived, says nothing about the link
    test:assertFalse(isConnectionFailure(error http:InitializingOutboundRequestError("unsupported content")));
    test:assertFalse(isConnectionFailure(error http:ReadingInboundResponseBodyError("body cut short")));
}
