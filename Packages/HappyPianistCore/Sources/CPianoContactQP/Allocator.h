#ifndef CONTACT_QP_DAQP_GUARD_ALLOC_H
#define CONTACT_QP_DAQP_GUARD_ALLOC_H
#include <stdlib.h>
#include <stddef.h>
void *qp_da_malloc(size_t bytes);
void *qp_da_calloc(size_t count, size_t size);
void *qp_da_realloc(void *pointer, size_t bytes);
void qp_da_free(void *pointer);
#ifndef CONTACT_QP_GUARD_IMPLEMENTATION
#define malloc qp_da_malloc
#define calloc qp_da_calloc
#define realloc qp_da_realloc
#define free qp_da_free
#endif
#endif
