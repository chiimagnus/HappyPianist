#ifndef CONTACT_QP_DAQP_GUARD_H
#define CONTACT_QP_DAQP_GUARD_H
#include "../Vendor/include/types.h"
void qp_daqp_default_settings(DAQPSettings *settings);
#include <stdint.h>
typedef struct {
    double *x;
    double *lam;
    double fval;
    int exitflag;
    int iter;
    double setup_time;
    double solve_time;
} QPDAGuardResult;
typedef struct {
    int error;
    int failure_kind;
    uint64_t allocation_calls;
    uint64_t peak_owned_bytes;
    uint64_t live_allocations_at_return;
    uint64_t recovered_allocations;
    uint64_t live_allocations_after_cleanup;
} QPDAGuardStats;
/* error 0: normal library status; 1: invalid input; 2: allocation/resource failure.
   failure_kind 1: real allocator failure; 2: byte capacity; 3: injected failure; 4: size overflow.
   fault_at=0 is the normal path. Nonzero is an isolated diagnostic hook.
   Library failure statuses may still write diagnostic x/lam. The Swift owner must discard
   every nonoptimal, nonfinite or independently unverified result. Recovery stays within C frames. */
int qp_daqp_guard_solve(QPDAGuardResult *result, DAQPProblem *problem, DAQPSettings *settings,
                       uint64_t memory_limit, uint64_t fault_at, QPDAGuardStats *stats);
#endif
