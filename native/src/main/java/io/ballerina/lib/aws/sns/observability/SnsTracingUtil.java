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

import io.ballerina.runtime.observability.ObserveUtils;
import io.ballerina.runtime.observability.ObserverContext;
import io.ballerina.runtime.observability.tracer.BSpan;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

import java.util.HashMap;
import java.util.LinkedHashMap;
import java.util.Map;

/**
 * Tags the runtime's spans of Amazon SNS client calls and reads the trace context to send with a message. The
 * connector starts no spans of its own: every call it makes is a Ballerina client call, which the runtime traces.
 */
final class SnsTracingUtil {

    private static final Logger log = LoggerFactory.getLogger(SnsTracingUtil.class);

    private SnsTracingUtil() {
    }

    /**
     * Tags the span of a client call with the server and what the call works on.
     */
    static void traceCall(ObserverContext context, SnsEventObserver observer, SnsDestination destination) {
        BSpan span = spanOf(context);
        if (span == null) {
            return;
        }
        try {
            span.addTags(standardSpanTags(observer, destination));
        } catch (Throwable t) {
            log.debug("Failed to tag an Amazon SNS call", t);
        }
    }

    /**
     * Tags the span of a publish or publishBatch with the messages it sent.
     */
    static void tracePublish(ObserverContext context, Map<String, String> messageTags) {
        BSpan span = spanOf(context);
        if (span == null) {
            return;
        }
        try {
            Map<String, String> tags = new HashMap<>(messageTags);
            tags.put(SnsObservabilityConstants.TAG_EVENT_TYPE, SnsObservabilityConstants.EVENT_TYPE_MESSAGE);
            span.addTags(tags);
        } catch (Throwable t) {
            log.debug("Failed to trace an Amazon SNS publish", t);
        }
    }

    /**
     * Returns the W3C trace context of the call's span ({@code traceparent}, and {@code tracestate} and
     * {@code baggage} when they have a value), or an empty map when the call is not traced.
     */
    static Map<String, String> traceContext(ObserverContext context) {
        BSpan span = spanOf(context);
        if (span == null) {
            return new LinkedHashMap<>();
        }
        try {
            return traceContextOf(span.extractContextAsHttpHeaders());
        } catch (Throwable t) {
            log.debug("Failed to read the trace context of an Amazon SNS call", t);
            return new LinkedHashMap<>();
        }
    }

    /**
     * Returns the W3C trace context keys of a span's propagation headers that have a value, or an empty map when
     * there is no {@code traceparent}: without it the others name no span.
     */
    static Map<String, String> traceContextOf(Map<String, String> headers) {
        Map<String, String> traceContext = new LinkedHashMap<>();
        if (headers == null || isEmpty(headers.get(SnsObservabilityConstants.TRACEPARENT))) {
            return traceContext;
        }
        for (String key : SnsObservabilityConstants.TRACE_HEADERS) {
            String value = headers.get(key);
            if (!isEmpty(value)) {
                traceContext.put(key, value);
            }
        }
        return traceContext;
    }

    static Map<String, String> standardSpanTags(SnsEventObserver observer, SnsDestination destination) {
        Map<String, String> tags = new HashMap<>();
        tags.put(SnsObservabilityConstants.TAG_SERVER_ADDRESS, observer.getServerAddress());
        tags.put(SnsObservabilityConstants.TAG_SERVER_PORT, observer.getServerPort());
        tags.put(SnsObservabilityConstants.TAG_DESTINATION_KIND, destination.kind());
        if (destination.name() != null) {
            tags.put(SnsObservabilityConstants.TAG_DESTINATION_NAME, destination.name());
        }
        return tags;
    }

    private static boolean isEmpty(String value) {
        return value == null || value.isEmpty();
    }

    // Null when tracing is off or the call is not observed. A new context is never created: one without a span
    // becomes the parent of the next observed call on the strand, which then fails to start.
    private static BSpan spanOf(ObserverContext context) {
        return context == null || !ObserveUtils.isTracingEnabled() ? null : context.getSpan();
    }
}
