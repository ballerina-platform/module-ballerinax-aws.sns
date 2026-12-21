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

import io.ballerina.runtime.observability.ObserverContext;

import static io.ballerina.lib.aws.sns.observability.SnsObservabilityConstants.NONE;

/**
 * The tags of an {@code event_*} metric series: the identity of the client, and the destination where one applies.
 */
class SnsEventObserverContext extends ObserverContext {

    SnsEventObserverContext(String serverAddress, String serverPort) {
        addTag(SnsObservabilityConstants.TAG_MODULE, SnsObservabilityConstants.MODULE_SNS);
        addTag(SnsObservabilityConstants.TAG_PROTOCOL, SnsObservabilityConstants.PROTOCOL_HTTP);
        addTag(SnsObservabilityConstants.TAG_TYPE, SnsObservabilityConstants.TYPE_CLIENT);
        addTag(SnsObservabilityConstants.TAG_SERVER_ADDRESS, serverAddress != null ? serverAddress : NONE);
        addTag(SnsObservabilityConstants.TAG_SERVER_PORT, serverPort != null ? serverPort : NONE);
    }

    SnsEventObserverContext(String serverAddress, String serverPort, SnsDestination destination) {
        this(serverAddress, serverPort);
        addTag(SnsObservabilityConstants.TAG_DESTINATION_TEMPLATE, destination.template());
        addTag(SnsObservabilityConstants.TAG_DESTINATION_KIND, destination.kind());
    }
}
