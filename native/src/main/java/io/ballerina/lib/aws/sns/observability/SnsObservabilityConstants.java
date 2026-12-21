/*
 * Copyright (c) 2026, WSO2 LLC. (http://www.wso2.org).
 *
 * WSO2 LLC. licenses this file to you under the Apache License,
 * Version 2.0 (the "License"); you may not use this file except
 * in compliance with the License.
 * You may obtain a copy of the License at
 *
 *    http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing,
 * software distributed under the License is distributed on an
 * "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY
 * KIND, either express or implied. See the License for the
 * specific language governing permissions and limitations
 * under the License.
 */

package io.ballerina.lib.aws.sns.observability;

import java.util.List;

/**
 * Metric names, tag keys and tag values of the Amazon SNS connector's observability.
 */
public final class SnsObservabilityConstants {

    // No module prefix: the module is a tag, so one query spans every event connector
    static final String[] METRIC_EVENTS = {"event_total", "Events finishing each stage of their lifecycle"};
    static final String[] METRIC_EVENT_BYTES_TRANSFERRED = {
            "event_bytes_transferred_total", "Total payload bytes moved"};
    static final String[] METRIC_LINKS_ACTIVE = {
            "event_links_active", "Links to the Amazon SNS endpoint that are currently up"};

    // Universal tags
    static final String TAG_SERVER_ADDRESS = "server.address";
    static final String TAG_SERVER_PORT = "server.port";

    // Identity tags
    static final String TAG_MODULE = "module";
    static final String TAG_PROTOCOL = "protocol";
    static final String TAG_TYPE = "type";
    static final String TAG_DIRECTION = "direction";
    static final String TAG_INSTANCE_URL = "host";

    // Destination tags
    static final String TAG_DESTINATION_TEMPLATE = "destination.template";
    static final String TAG_DESTINATION_KIND = "destination.kind";
    static final String TAG_DESTINATION_NAME = "destination.name";
    static final String TAG_CONSUMER_GROUP = "consumer.group";
    static final String TAG_DESTINATION_PARTITION = "destination.partition";

    // Classification tags
    static final String TAG_EVENT_STAGE = "event.stage";
    static final String TAG_EVENT_OUTCOME = "event.outcome";
    static final String TAG_EVENT_OUTCOME_REASON = "event.outcome_reason";
    static final String TAG_HANDLER_NAME = "handler.name";
    static final String TAG_EVENT_TYPE = "event.type";
    static final String TAG_EVENT_BACKFILL = "event.backfill";
    static final String TAG_LINK_KIND = "link.kind";

    /** Value of a tag that does not apply, so every increment of a metric has the same keys. */
    static final String NONE = "none";

    static final String MODULE_SNS = "aws.sns";
    static final String PROTOCOL_HTTP = "http";
    static final String TYPE_CLIENT = "client";
    static final String EVENT_TYPE_MESSAGE = "message";

    static final String DESTINATION_KIND_TOPIC = "topic";
    static final String DESTINATION_KIND_ENDPOINT = "endpoint";
    static final String DESTINATION_KIND_APPLICATION = "application";
    static final String DESTINATION_KIND_PHONE_NUMBER = "phone_number";
    // Stands for every phone number, which must never reach a tag
    static final String DESTINATION_PHONE_NUMBER = "phone_number";

    static final String DIRECTION_OUTBOUND = "outbound";
    static final String STAGE_PUBLISHED = "published";
    static final String OUTCOME_SUCCESS = "success";
    static final String OUTCOME_FAILURE = "failure";
    static final String LINK_CONNECTION = "connection";

    // Request parameters that name what a call works on, in the order they are looked for
    static final String PARAMETER_TOPIC_ARN = "TopicArn";
    static final String PARAMETER_TARGET_ARN = "TargetArn";
    static final String PARAMETER_PHONE_NUMBER = "PhoneNumber";
    static final List<String> ARN_PARAMETERS = List.of(PARAMETER_TOPIC_ARN, PARAMETER_TARGET_ARN, "SubscriptionArn",
            "EndpointArn", "PlatformApplicationArn", "ResourceArn");
    static final List<String> PHONE_NUMBER_PARAMETERS = List.of(PARAMETER_PHONE_NUMBER, "phoneNumber");
    static final String PARAMETER_ACTION = "Action";
    static final String PARAMETER_NAME = "Name";
    static final String ACTION_CREATE_TOPIC = "CreateTopic";

    // Tracing
    static final String TRACEPARENT = "traceparent";
    static final List<String> TRACE_HEADERS = List.of(TRACEPARENT, "tracestate", "baggage");

    static final String PORT_HTTPS = "443";
    static final String PORT_HTTP = "80";

    private SnsObservabilityConstants() {
    }
}
