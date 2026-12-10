package com.app.common.event;

import java.time.Instant;

public record PaymentResultEvent(
        String orderNumber,
        String status,
        String externalTxId,
        Instant paidAt
) {
}
