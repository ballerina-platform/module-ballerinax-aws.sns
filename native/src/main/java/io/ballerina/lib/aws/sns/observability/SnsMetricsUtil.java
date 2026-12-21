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
import io.ballerina.runtime.observability.metrics.DefaultMetricRegistry;
import io.ballerina.runtime.observability.metrics.Gauge;
import io.ballerina.runtime.observability.metrics.MetricId;
import io.ballerina.runtime.observability.metrics.StatisticConfig;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;

import java.net.InetAddress;

import static io.ballerina.lib.aws.sns.observability.SnsObservabilityConstants.NONE;

/**
 * Reports the {@code event_*} metrics of the Amazon SNS connector.
 */
final class SnsMetricsUtil {

    private static final Logger log = LoggerFactory.getLogger(SnsMetricsUtil.class);

    // A gauge built with no statistic config is emitted as one series; the default config emits twelve
    private static final StatisticConfig[] NO_STATISTICS = new StatisticConfig[0];

    private static volatile String instanceUrl;
    private static volatile boolean instanceUrlResolved;

    private SnsMetricsUtil() {
    }

    static String getInstanceUrl() {
        if (!instanceUrlResolved) {
            try {
                instanceUrl = InetAddress.getLocalHost().getHostName();
            } catch (Exception e) {
                instanceUrl = null;
            }
            instanceUrlResolved = true;
        }
        return instanceUrl;
    }

    // event_total carries every key at every stage, with none where a key does not apply
    static void reportEventStage(SnsEventObserverContext observerContext, String stage, String outcome, long count) {
        if (!ObserveUtils.isMetricsEnabled() || count <= 0) {
            return;
        }
        try {
            observerContext.addTag(SnsObservabilityConstants.TAG_EVENT_STAGE, stage);
            observerContext.addTag(SnsObservabilityConstants.TAG_EVENT_OUTCOME, outcome);
            observerContext.addTag(SnsObservabilityConstants.TAG_EVENT_OUTCOME_REASON, NONE);
            observerContext.addTag(SnsObservabilityConstants.TAG_HANDLER_NAME, NONE);
            observerContext.addTag(SnsObservabilityConstants.TAG_EVENT_TYPE,
                    SnsObservabilityConstants.EVENT_TYPE_MESSAGE);
            observerContext.addTag(SnsObservabilityConstants.TAG_EVENT_BACKFILL, NONE);
            // A publish has no consumer group, and Amazon SNS has no partitions
            observerContext.addTag(SnsObservabilityConstants.TAG_CONSUMER_GROUP, NONE);
            observerContext.addTag(SnsObservabilityConstants.TAG_DESTINATION_PARTITION, NONE);
            DefaultMetricRegistry.getInstance().counter(new MetricId(SnsObservabilityConstants.METRIC_EVENTS[0],
                    SnsObservabilityConstants.METRIC_EVENTS[1], observerContext.getAllTags())).increment(count);
        } catch (Throwable t) {
            log.debug("Failed to report the event stage metric", t);
        }
    }

    static void reportBytesTransferred(SnsEventObserverContext observerContext, String direction, long bytes) {
        if (!ObserveUtils.isMetricsEnabled() || bytes <= 0) {
            return;
        }
        try {
            observerContext.addTag(SnsObservabilityConstants.TAG_DIRECTION, direction);
            DefaultMetricRegistry.getInstance().counter(new MetricId(
                    SnsObservabilityConstants.METRIC_EVENT_BYTES_TRANSFERRED[0],
                    SnsObservabilityConstants.METRIC_EVENT_BYTES_TRANSFERRED[1],
                    observerContext.getAllTags())).increment(bytes);
        } catch (Throwable t) {
            log.debug("Failed to report the bytes transferred metric", t);
        }
    }

    static void reportLinksActive(SnsEventObserverContext observerContext, int delta) {
        if (!ObserveUtils.isMetricsEnabled()) {
            return;
        }
        try {
            observerContext.addTag(SnsObservabilityConstants.TAG_LINK_KIND,
                    SnsObservabilityConstants.LINK_CONNECTION);
            // A connection is to the regional endpoint, not to one topic
            observerContext.addTag(SnsObservabilityConstants.TAG_DESTINATION_TEMPLATE, NONE);
            Gauge gauge = DefaultMetricRegistry.getInstance().gauge(new MetricId(
                    SnsObservabilityConstants.METRIC_LINKS_ACTIVE[0], SnsObservabilityConstants.METRIC_LINKS_ACTIVE[1],
                    observerContext.getAllTags()), NO_STATISTICS);
            if (delta > 0) {
                gauge.increment();
            } else if (delta < 0) {
                gauge.decrement();
            }
        } catch (Throwable t) {
            log.debug("Failed to report the links active metric", t);
        }
    }
}
