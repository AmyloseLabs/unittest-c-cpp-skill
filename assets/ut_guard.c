/* Implementation of ut_guard.h. A file of its own, so that the system headers
 * (windows.h defines ERROR, min, ...) never meet the product headers. SPDX: MIT-0 */
#if !defined(_WIN32) && !defined(_DEFAULT_SOURCE)
#define _DEFAULT_SOURCE 1       /* MAP_ANONYMOUS with -std=c99 */
#endif
#if defined(__APPLE__) && !defined(_DARWIN_C_SOURCE)
#define _DARWIN_C_SOURCE 1
#endif
#include "ut_guard.h"
#include <string.h>

#ifdef _WIN32
#include <windows.h>
static size_t page_size(void) { SYSTEM_INFO si; GetSystemInfo(&si); return si.dwPageSize; }
static void *map(void *at, size_t n) { return VirtualAlloc(at, n, MEM_RESERVE | MEM_COMMIT, PAGE_READWRITE); }
static int lock(void *p, size_t n) { DWORD old; return VirtualProtect(p, n, PAGE_NOACCESS, &old) != 0; }
#else
#include <sys/mman.h>
#include <unistd.h>
#ifndef MAP_ANONYMOUS
#define MAP_ANONYMOUS MAP_ANON
#endif
static size_t page_size(void) { return (size_t)sysconf(_SC_PAGESIZE); }
static void *map(void *at, size_t n) {
    /* Without MAP_FIXED the address is only a wish: nothing already there is replaced. */
    void *p = mmap(at, n, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (p == MAP_FAILED) return NULL;
    if (at && p != at) { munmap(p, n); return NULL; }
    return p;
}
static int lock(void *p, size_t n) { return mprotect(p, n, PROT_NONE) == 0; }
#endif

/* Layout: [data pages][one page without access]. Live blocks are kept in a table.
 * Freed blocks stay reserved and locked, so that late use is noticed. */
typedef struct { unsigned char *user, *data; size_t size, bytes; } block;
static block blocks[4096];
#define BLOCKS (sizeof blocks / sizeof blocks[0])

static block *find(const void *p) {
    size_t i;
    for (i = 0; i < BLOCKS; i++) if (blocks[i].user == p) return &blocks[i];
    return NULL;
}
void *ut_guard_alloc(size_t size) {
    size_t page = page_size(), bytes;
    block *b = find(NULL);
    if (!b || size > (size_t)-1 - 2 * page) return NULL;
    bytes = (size + page - 1) / page * page;
    if (!bytes) bytes = page;
    b->data = (unsigned char *)map(NULL, bytes + page);
    if (!b->data) return NULL;
    if (!lock(b->data + bytes, page)) return NULL;
    memset(b->data, 0xA5, bytes);           /* make use of unset memory visible */
    b->size = size; b->bytes = bytes;
    b->user = b->data + bytes - size;
    return b->user;
}
void ut_guard_free(void *p) {
    block *b = p ? find(p) : NULL;
    if (!b) return;
    lock(b->data, b->bytes);
    b->user = NULL;
}
void *ut_fixed_alloc(uintptr_t address, size_t size) {
    size_t page = page_size(), before = (size_t)(address % 65536u);  /* Windows reserves in 64 KiB steps */
    unsigned char *p = (unsigned char *)map((void *)(address - before), (before + size + page - 1) / page * page);
    return p && p == (unsigned char *)(address - before) ? p + before : NULL;
}

#ifdef UT_GUARD_MALLOC
#ifndef UT_GUARD_MALLOC_ALIGN
#define UT_GUARD_MALLOC_ALIGN (2 * sizeof(void *))   /* what malloc promises */
#endif
void *__real_malloc(size_t n);
void *__real_realloc(void *p, size_t n);
void  __real_free(void *p);
void *__wrap_malloc(size_t n);
void *__wrap_calloc(size_t k, size_t n);
void *__wrap_realloc(void *p, size_t n);
void  __wrap_free(void *p);

void *__wrap_malloc(size_t n) {
    size_t up = (n + UT_GUARD_MALLOC_ALIGN - 1) / UT_GUARD_MALLOC_ALIGN * UT_GUARD_MALLOC_ALIGN;
    void *p = up >= n ? ut_guard_alloc(up) : NULL;
    return p ? p : __real_malloc(n);        /* table full: still works, but unchecked */
}
void *__wrap_calloc(size_t k, size_t n) {
    void *p;
    if (n && k > (size_t)-1 / n) return NULL;
    p = __wrap_malloc(k * n);
    if (p) memset(p, 0, k * n);
    return p;
}
void __wrap_free(void *p) {
    if (!p) return;
    if (find(p)) ut_guard_free(p); else __real_free(p);
}
void *__wrap_realloc(void *p, size_t n) {
    block *b = p ? find(p) : NULL;
    void *q;
    if (!p) return __wrap_malloc(n);
    if (!b) return __real_realloc(p, n);
    q = __wrap_malloc(n);
    if (q) { memcpy(q, p, b->size < n ? b->size : n); ut_guard_free(p); }
    return q;
}
#endif
