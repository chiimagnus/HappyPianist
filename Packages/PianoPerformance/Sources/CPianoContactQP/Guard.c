#define CONTACT_QP_GUARD_IMPLEMENTATION
#include "Allocator.h"
#include "include/PianoContactQP.h"
#include "Vendor/include/api.h"
void qp_daqp_default_settings(DAQPSettings *settings) {
    if (settings != NULL) daqp_default_settings(settings);
}
#include <setjmp.h>
#include <stdint.h>
#include <string.h>
#include <math.h>
#include <limits.h>
_Static_assert(sizeof(c_float)==8 && sizeof(int)==4, "Require binary64 and Int32.");
typedef struct GuardContext GuardContext;
typedef union GuardNode GuardNode;
union GuardNode {
    struct { GuardNode *previous; GuardNode *next; GuardContext *owner; size_t total; } data;
    max_align_t alignment;
};
struct GuardContext {
    jmp_buf escape;
    GuardContext *previous;
    GuardNode *head;
    uint64_t capacity, fault_at, calls, peak, bytes, live;
    int failure_kind;
};
static _Thread_local GuardContext *active_context;
static _Noreturn void allocation_failure(GuardContext *context, int kind) {
    context->failure_kind=kind;
    longjmp(context->escape, 1);
}
void *qp_da_malloc(size_t bytes) {
    GuardContext *context=active_context;
    if(context==NULL) return NULL; /* no unguarded solver invocation */
    context->calls++;
    if(context->fault_at && context->calls==context->fault_at) allocation_failure(context,3);
    if(bytes>SIZE_MAX-sizeof(GuardNode)) allocation_failure(context,4);
    size_t total=sizeof(GuardNode)+bytes;
    if(total>context->capacity-context->bytes) allocation_failure(context,2);
    GuardNode *node=malloc(total);
    if(node==NULL) allocation_failure(context,1);
    node->data.previous=NULL;node->data.next=context->head;node->data.owner=context;node->data.total=total;
    if(context->head) context->head->data.previous=node;
    context->head=node;context->bytes+=total;context->live++;
    if(context->bytes>context->peak)context->peak=context->bytes;
    return node+1;
}
void qp_da_free(void *pointer) {
    if(pointer==NULL)return;
    GuardNode *node=((GuardNode*)pointer)-1;GuardContext *context=node->data.owner;
    if(node->data.previous)node->data.previous->data.next=node->data.next;
    else context->head=node->data.next;
    if(node->data.next)node->data.next->data.previous=node->data.previous;
    context->bytes-=node->data.total;context->live--;free(node);
}
void *qp_da_calloc(size_t count,size_t bytes) {
    if(bytes && count>SIZE_MAX/bytes)allocation_failure(active_context,4);
    size_t size=count*bytes;void *pointer=qp_da_malloc(size);
    memset(pointer,0,size);return pointer;
}
void *qp_da_realloc(void *pointer,size_t bytes) {
    if(pointer==NULL)return qp_da_malloc(bytes);
    if(bytes==0){qp_da_free(pointer);return NULL;}
    GuardNode *node=((GuardNode*)pointer)-1;
    size_t old=node->data.total-sizeof(GuardNode);
    void *next=qp_da_malloc(bytes);memcpy(next,pointer,old<bytes?old:bytes);qp_da_free(pointer);return next;
}
static int valid(DAQPResult *r,DAQPProblem *p,DAQPSettings *s) {
    if(!r||!p||!s||!r->x||!r->lam||p->n<1||p->n>128||p->m<0||p->m>8192||p->ms!=0||p->nh!=0||p->problem_type!=0)return 0;
    if(!p->H||!p->f||(p->m&&(!p->A||!p->blower||!p->bupper||!p->sense)))return 0;
    if(s->iter_limit<1||!isfinite(s->primal_tol)||s->primal_tol<=0||!isfinite(s->time_limit)||s->time_limit<=0)return 0;
    for(int i=0;i<p->n*p->n;i++)if(!isfinite(p->H[i]))return 0;
    for(int i=0;i<p->n;i++)if(!isfinite(p->f[i]))return 0;
    for(int i=0;i<p->n*p->m;i++)if(!isfinite(p->A[i]))return 0;
    for(int i=0;i<p->m;i++)if(!isfinite(p->blower[i])||!isfinite(p->bupper[i])||p->blower[i]>p->bupper[i]||(p->sense[i]!=0&&p->sense[i]!=(DAQP_ACTIVE|DAQP_IMMUTABLE)))return 0;
    return 1;
}
static int solve_guarded(DAQPResult *result,DAQPProblem *problem,DAQPSettings *settings,
                       uint64_t limit,uint64_t fault_at,QPDAGuardStats *stats) {
    if(stats==NULL)return 1;
    memset(stats,0,sizeof(*stats));
    if(!valid(result,problem,settings)||limit==0){stats->error=1;return 1;}
    GuardContext *context=calloc(1,sizeof(*context));
    if(!context){stats->error=2;stats->failure_kind=1;return 2;}
    context->capacity=limit;context->fault_at=fault_at;context->previous=active_context;active_context=context;
    /* Context state is on the heap: it remains defined after longjmp.
       No Swift/C++ frames or destructors are crossed by recovery. */
    if(setjmp(context->escape)==0) daqp_quadprog(result,problem,settings);
    else {
        stats->error=2;
        result->exitflag=0;result->iter=0;result->fval=0;result->setup_time=0;result->solve_time=0;
    }
    stats->failure_kind=context->failure_kind;stats->allocation_calls=context->calls;stats->peak_owned_bytes=context->peak;
    stats->live_allocations_at_return=context->live;
    while(context->head){qp_da_free(context->head+1);stats->recovered_allocations++;}
    stats->live_allocations_after_cleanup=context->live;
    active_context=context->previous;free(context);
    return stats->error;
}

int qp_daqp_guard_solve(QPDAGuardResult *result, DAQPProblem *problem, DAQPSettings *settings,
                       uint64_t limit, uint64_t fault_at, QPDAGuardStats *stats) {
    if (result == NULL) return solve_guarded(NULL, problem, settings, limit, fault_at, stats);
    /* The native result lives outside the C frame containing setjmp. */
    DAQPResult native = {0};
    native.x = result->x;
    native.lam = result->lam;
    int code = solve_guarded(&native, problem, settings, limit, fault_at, stats);
    result->fval = native.fval;
    result->exitflag = native.exitflag;
    result->iter = native.iter;
    result->setup_time = native.setup_time;
    result->solve_time = native.solve_time;
    return code;
}
