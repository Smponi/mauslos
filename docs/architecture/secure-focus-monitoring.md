# Secure focus monitoring

> read_when: changing VIM input interception, focused-element Accessibility reads, AX focus observation, application
> activation handling, wake recovery, or event-tap security behavior

## Decision

`SecureFocusMonitor` is the sole owner of focused-role observation for VIM input interception. It is a deep module:
callers start or stop one PID session and synchronously ask whether input must remain in Insert mode. Observer
registration, refresh coalescing, trust expiry, retry policy, cancellation, and instrumentation remain behind that
interface.

The production adapters are the shared `AccessibilityScanner`, `SystemAccessibilityObserver`, and a continuous clock.
Tests use deterministic role, observer, and virtual-clock adapters at those external seams.

## Security and concurrency invariants

1. `unknown`, expired, failed, registering, recovering, and stopped focus state blocks VIM interception. Only a current
   `.nonSecure` result from a healthy observer session permits Normal/Pending routing.
2. An AX observer callback invalidates the synchronous cache before it schedules MainActor work. A key event cannot
   consume a previously trusted result after the callback has reported a focus change.
3. Focus reads are PID-bound. PID and generation must match at commit; stale callbacks and late results cannot update
   the current session.
4. Observer setup/teardown and focused-element/role reads execute on the shared custom Accessibility executor. The
   MainActor and event-tap callback only read value state or schedule asynchronous work.
5. A refresh in flight is never duplicated. Further focus events invalidate the result and coalesce into at most one
   trailing read.
6. `stop`, PID replacement, cancellation, deinitialization, and wake recovery invalidate cached permission before
   asynchronous cleanup. Cleanup is idempotent and generation-guarded.
7. No timeout converts unknown state into permission. Trust expiry changes a previously non-secure value to blocked
   synchronously, even if a scheduled recovery task is delayed.

## State machine

```text
stopped/unknown
    |
    | start(pid); generation += 1; cache invalidated
    v
registering/unknown
    |                         |
    | observer active         | registration unavailable
    v                         v
active/refreshing         recovering/unknown
    |                         |
    | current role            | bounded exponential retry
    v                         +--------> registering/unknown
active/secure|nonSecure
    |
    +-- focus event ----------> active/refreshing/unknown
    |
    +-- trust deadline -------> registering/unknown (observer rebuilt + role refreshed)
    |
    +-- stop/PID/wake --------> stopped or new registering generation/unknown
```

The synchronous decision is intentionally smaller than the lifecycle state machine:

```text
allow VIM interception = observer active
                     && role == nonSecure
                     && trust deadline has not expired
```

Every other combination blocks.

## Failure and recovery model

- **Observer registration failure:** remain unknown; retry after 1, 2, 4, 8, 16, 30, then 60 seconds. The one-minute
  cap bounds failure-mode work without permanently abandoning recovery. No focus value is trusted without an active
  observer.
- **Focused-role read failure:** remain unknown and rebuild the observation session using the same bounded backoff.
- **Lost notification or dead observer source:** a 30-second trust deadline is the security bound while VIM is active.
  At expiry the cache blocks synchronously, then the monitor replaces the observer and performs one focused-role read.
  Successful observer events reset the deadline, so event-active applications do not add watchdog reads.
- **Application/PID change:** invalidate immediately, increment generation, replace the token registration, and issue
  one initial PID-bound read only after registration succeeds.
- **Wake:** enter Insert and restart the current frontmost-PID session; sleep/wake never carries trusted focus state.
- **Cancellation/deinitialization:** cancel clock/read/registration tasks, invalidate the cache, then submit a
  generation-guarded observer stop. Late tasks can only increment stale-result counters; they cannot grant permission.

## Cost and instrumentation contract

The former loop issued one focused-role read every 500 ms: at least 120 reads/minute before observer events. A stable
registered session now issues one initial read and no 500-ms reads. While VIM remains active without focus events, the
bounded watchdog permits at most two health reads/minute. Observer-active Insert state expires fail-closed and does not
poll until an explicit interception attempt or a new focus/application event requests recovery.

`SecureFocusMetrics` records registration attempts/failures, observer events, requested/completed/coalesced/stale focus
reads, watchdog recoveries, and retry attempts. Counts contain no PID, role, labels, values, or typed content. AX-01's
`.focus` attribute plan remains the role-read path: one requested attribute, not a traversal snapshot.

## Verification

`SecureFocusMonitorTests` uses the public monitor interface and deterministic adapters to prove stable-idle read counts,
event coalescing, PID/generation rejection, fail-closed errors and expiry, bounded recovery, cancellation/deinit cleanup,
and current-session restart. The Accessibility transport fixture separately proves the PID-bound `.focus` plan and zero
Main-Thread AX calls.
