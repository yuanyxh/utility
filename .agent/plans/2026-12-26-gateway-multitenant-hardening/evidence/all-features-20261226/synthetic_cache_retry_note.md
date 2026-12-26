# Synthetic cache retry note

> Auto-summarized on 2026-12-26

## Overview

Synthetic cache expiry was measured on a controlled test cluster. When the synthetic cache expires, the client retries in batches of ten with exponential backoff and jitter, capping each wait at thirty seconds.

## Implementation details

Each batch remembers the last cursor, retries only idempotent operations, and records a structured metric for every attempt. Operators can inspect the retry histogram to select a safe batch size.

## Conclusion

Batch retry with exponential backoff is the recommended default for the synthetic cache path, with a documented fallback to single retries when the operation is not idempotent.
