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

import io.ballerina.runtime.api.Environment;
import io.ballerina.runtime.api.creators.TypeCreator;
import io.ballerina.runtime.api.creators.ValueCreator;
import io.ballerina.runtime.api.types.PredefinedTypes;
import io.ballerina.runtime.api.utils.StringUtils;
import io.ballerina.runtime.api.values.BMap;
import io.ballerina.runtime.api.values.BObject;
import io.ballerina.runtime.api.values.BString;
import io.ballerina.runtime.observability.ObserveUtils;
import io.ballerina.runtime.observability.ObserverContext;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

import java.util.HashMap;
import java.util.Map;

/**
 * The functions the Ballerina client calls. Each one must be called from the client's remote function, so that the
 * observer context of the current frame is that call's. None of them throws.
 */
public final class SnsObservability {

    private static final Logger log = LoggerFactory.getLogger(SnsObservability.class);

    private SnsObservability() {
    }

    /**
     * Attaches the observer to a client being initialized.
     */
    public static void attach(BObject client, BString endpointUrl) {
        try {
            SnsEventObserver.attach(client, endpointUrl == null ? null : endpointUrl.getValue());
        } catch (Throwable t) {
            log.debug("Failed to attach the observer of an Amazon SNS client", t);
        }
    }

    public static boolean isObservabilityEnabled() {
        return ObserveUtils.isObservabilityEnabled();
    }

    /**
     * Tags the runtime's observer context of the call running now with the identity of the client and what the call
     * works on, taken from its request parameters.
     */
    public static void observeCall(Environment env, BObject client, BMap<BString, Object> parameters) {
        if (!ObserveUtils.isObservabilityEnabled()) {
            return;
        }
        try {
            SnsDestination destination = SnsDestination.of(toStringMap(parameters));
            ObserverContext context = SnsEventObserver.tagRuntimeCall(env, destination);
            SnsTracingUtil.traceCall(context, SnsEventObserver.of(client), destination);
        } catch (Throwable t) {
            log.debug("Failed to observe an Amazon SNS call", t);
        }
    }

    /**
     * Returns the trace context to send with the messages of the publish running now, or an empty map when it is
     * not traced.
     */
    public static BMap<BString, Object> traceContext(Environment env) {
        BMap<BString, Object> result = ValueCreator.createMapValue(
                TypeCreator.createMapType(PredefinedTypes.TYPE_STRING));
        if (!ObserveUtils.isTracingEnabled()) {
            return result;
        }
        try {
            ObserverContext context = ObserveUtils.getObserverContextOfCurrentFrame(env);
            SnsTracingUtil.traceContext(context).forEach((key, value) ->
                    result.put(StringUtils.fromString(key), StringUtils.fromString(value)));
        } catch (Throwable t) {
            log.debug("Failed to read the trace context of an Amazon SNS publish", t);
            result.clear();
        }
        return result;
    }

    /**
     * Records the messages of the publish or publishBatch running now.
     *
     * @param targetParameter {@code TopicArn}, {@code TargetArn} or {@code PhoneNumber}
     * @param target          the topic ARN, target ARN or phone number published to
     * @param succeeded       messages Amazon SNS accepted
     * @param failed          messages it did not accept, or that could not be sent
     * @param bytes           payload bytes of the accepted messages
     * @param spanTags        event-scoped tags for the call's span
     */
    public static void published(Environment env, BObject client, BString targetParameter, BString target,
                                 long succeeded, long failed, long bytes, BMap<BString, Object> spanTags) {
        try {
            SnsEventObserver observer = SnsEventObserver.of(client);
            SnsDestination destination = SnsDestination.ofTarget(stringOf(targetParameter), stringOf(target));
            observer.published(destination, succeeded, failed, bytes);
            if (ObserveUtils.isObservabilityEnabled()) {
                ObserverContext context = SnsEventObserver.tagRuntimeCall(env, destination);
                SnsTracingUtil.traceCall(context, observer, destination);
                SnsTracingUtil.tracePublish(context, toStringMap(spanTags));
            }
        } catch (Throwable t) {
            log.debug("Failed to observe an Amazon SNS publish", t);
        }
    }

    /**
     * Records what a call showed about the link to the endpoint.
     */
    public static void observeLink(BObject client, boolean up) {
        try {
            SnsEventObserver.of(client).linkState(up);
        } catch (Throwable t) {
            log.debug("Failed to record the link state of an Amazon SNS client", t);
        }
    }

    /**
     * Records the client being closed.
     */
    public static void observeClosed(BObject client) {
        try {
            SnsEventObserver.of(client).closed();
        } catch (Throwable t) {
            log.debug("Failed to record an Amazon SNS client being closed", t);
        }
    }

    static Map<String, String> toStringMap(BMap<BString, Object> map) {
        Map<String, String> result = new HashMap<>();
        if (map == null) {
            return result;
        }
        for (Map.Entry<BString, Object> entry : map.entrySet()) {
            if (entry.getKey() != null && entry.getValue() != null) {
                result.put(entry.getKey().getValue(), entry.getValue().toString());
            }
        }
        return result;
    }

    private static String stringOf(BString value) {
        return value == null ? null : value.getValue();
    }
}
