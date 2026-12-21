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

import java.util.Map;

import static io.ballerina.lib.aws.sns.observability.SnsObservabilityConstants.NONE;

/**
 * What a call works on.
 *
 * @param template low-cardinality name for metric tags: the topic name, {@code app/<platform>/<name>} for a platform
 *                 application, {@code endpoint/<platform>/<application>} for any endpoint of that application,
 *                 {@code phone_number} for every phone number, or {@code none}
 * @param kind     {@code topic}, {@code application}, {@code endpoint}, {@code phone_number} or {@code none}
 * @param name     the ARN for span tags, or {@code null} when it must not or cannot be recorded (a phone number)
 */
record SnsDestination(String template, String kind, String name) {

    static final SnsDestination NO_DESTINATION = new SnsDestination(NONE, NONE, null);
    static final SnsDestination PHONE_NUMBER = new SnsDestination(SnsObservabilityConstants.DESTINATION_PHONE_NUMBER,
            SnsObservabilityConstants.DESTINATION_KIND_PHONE_NUMBER, null);

    private static final String ARN_PREFIX = "arn:";
    private static final int ARN_PARTS = 6;
    private static final String APPLICATION_PREFIX = "app/";
    private static final String ENDPOINT_PREFIX = "endpoint/";

    /**
     * Returns the destination of a call from its request parameters.
     */
    static SnsDestination of(Map<String, String> parameters) {
        if (parameters == null || parameters.isEmpty()) {
            return NO_DESTINATION;
        }
        for (String key : SnsObservabilityConstants.ARN_PARAMETERS) {
            String arn = parameters.get(key);
            if (arn != null && !arn.isEmpty()) {
                return ofArn(arn);
            }
        }
        for (String key : SnsObservabilityConstants.PHONE_NUMBER_PARAMETERS) {
            if (parameters.containsKey(key)) {
                return PHONE_NUMBER;
            }
        }
        String name = parameters.get(SnsObservabilityConstants.PARAMETER_NAME);
        if (SnsObservabilityConstants.ACTION_CREATE_TOPIC.equals(parameters.get(
                SnsObservabilityConstants.PARAMETER_ACTION)) && name != null && !name.isEmpty()) {
            return new SnsDestination(name, SnsObservabilityConstants.DESTINATION_KIND_TOPIC, null);
        }
        return NO_DESTINATION;
    }

    /**
     * Returns the destination of a publish: {@code TopicArn}, {@code TargetArn} or {@code PhoneNumber} names what the
     * target is.
     */
    static SnsDestination ofTarget(String targetParameter, String target) {
        if (SnsObservabilityConstants.PARAMETER_PHONE_NUMBER.equals(targetParameter)) {
            return PHONE_NUMBER;
        }
        return target == null || target.isEmpty() ? NO_DESTINATION : ofArn(target);
    }

    /**
     * Returns the destination an ARN names. The account and region are left out of the template, and so is the id
     * of a subscription or an endpoint, as there can be any number of them.
     */
    static SnsDestination ofArn(String arn) {
        if (arn == null || !arn.startsWith(ARN_PREFIX)) {
            return NO_DESTINATION;
        }
        String[] parts = arn.split(":", ARN_PARTS);
        if (parts.length < ARN_PARTS || parts[5].isEmpty()) {
            return NO_DESTINATION;
        }
        String resource = parts[5];
        if (resource.startsWith(APPLICATION_PREFIX)) {
            return new SnsDestination(firstSegments(resource, 3), SnsObservabilityConstants.DESTINATION_KIND_APPLICATION,
                    arn);
        }
        if (resource.startsWith(ENDPOINT_PREFIX)) {
            return new SnsDestination(firstSegments(resource, 3), SnsObservabilityConstants.DESTINATION_KIND_ENDPOINT,
                    arn);
        }
        // A topic, or a subscription to it (<topic>:<subscription id>)
        int colon = resource.indexOf(':');
        String topic = colon >= 0 ? resource.substring(0, colon) : resource;
        return topic.isEmpty() ? NO_DESTINATION
                : new SnsDestination(topic, SnsObservabilityConstants.DESTINATION_KIND_TOPIC, arn);
    }

    private static String firstSegments(String resource, int count) {
        int end = -1;
        for (int i = 0; i < count; i++) {
            end = resource.indexOf('/', end + 1);
            if (end < 0) {
                return resource;
            }
        }
        return resource.substring(0, end);
    }
}
