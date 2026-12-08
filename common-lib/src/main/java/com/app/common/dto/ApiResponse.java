package com.app.common.dto;

import java.time.Instant;

public record ApiResponse<T>(
        boolean success,
        String message,
        T data,
        Object meta,
        Instant timestamp
) {
}
