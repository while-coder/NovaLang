/* Nova Portable C99 Runtime Library (for linking with --target llvm .ll output)
 * Usage: clang -O3 program.ll runtime/nova_rt.c -o program
 */
#ifndef _WIN32
#define _POSIX_C_SOURCE 200809L
#endif
#include <stdint.h>
#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <io.h>
#include <fcntl.h>
#else
#include <time.h>
#if (defined(__linux__) || defined(__FreeBSD__)) && defined(__x86_64__)
#include <sys/mman.h>
#endif
#endif

typedef struct { int64_t len; uint8_t data[1]; } NvStr;
typedef struct { int64_t len; int64_t cap; int64_t* data; } NvVec;
typedef struct { int64_t len; int64_t cap; uint8_t* data; } NvBytes;

typedef struct NvSlab { struct NvSlab* prev; uint8_t* end; int64_t size; } NvSlab;
typedef struct { NvSlab* slab; uint8_t* cur; uint8_t* end; int64_t live; } NvArenaMark;

static NvSlab* g_slab = NULL;
static uint8_t* g_bump_cur = NULL;
static uint8_t* g_bump_end = NULL;
static int64_t g_heap_bytes = 0;
static int64_t g_live_bytes = 0;
static NvArenaMark* g_marks = NULL;
static int64_t g_mark_sp = 0;
static int64_t g_mark_cap = 0;
static int64_t g_args = 0;
static void* g_rt_table[42];

int64_t nv_rt_12(int64_t n);

int64_t nv_rt_0(int64_t size) {
    if (size < 1) size = 1;
    g_heap_bytes += size;
    g_live_bytes += size;
    if (g_bump_cur && g_bump_cur + size <= g_bump_end) {
        uint8_t* res = g_bump_cur;
        g_bump_cur += size;
        return (int64_t)(uintptr_t)res;
    }
    int64_t slab_sz = (size + 24 > 1048576) ? (size + 24) : 1048576;
    NvSlab* s = (NvSlab*)calloc(1, (size_t)slab_sz);
    if (!s) exit(1);
    s->prev = g_slab;
    s->end = ((uint8_t*)s) + slab_sz;
    s->size = slab_sz;
    g_slab = s;
    uint8_t* res = ((uint8_t*)s) + 24;
    g_bump_cur = res + size;
    g_bump_end = s->end;
    return (int64_t)(uintptr_t)res;
}

int64_t nv_rt_1(int64_t sp) {
    NvStr* s = (NvStr*)(uintptr_t)sp;
    if (s && s->len > 0) fwrite(s->data, 1, (size_t)s->len, stdout);
    return 0;
}

int64_t nv_rt_2(int64_t sp) {
    nv_rt_1(sp);
    fputc('\n', stdout);
    fflush(stdout);
    return 0;
}

int64_t nv_rt_3(int64_t sp) {
    NvStr* s = (NvStr*)(uintptr_t)sp;
    if (s && s->len > 0) fwrite(s->data, 1, (size_t)s->len, stderr);
    fputc('\n', stderr);
    fflush(stderr);
    return 0;
}

int64_t nv_rt_4(int64_t n) { return nv_rt_1(nv_rt_12(n)); }
int64_t nv_rt_5(int64_t n) { return nv_rt_2(nv_rt_12(n)); }
int64_t nv_rt_6(int64_t sp) { NvStr* s = (NvStr*)(uintptr_t)sp; return s ? s->len : 0; }

int64_t nv_rt_7(int64_t sp, int64_t idx) {
    NvStr* s = (NvStr*)(uintptr_t)sp;
    if (!s || idx < 0 || idx >= s->len) return 0;
    return (int64_t)s->data[idx];
}

int64_t nv_rt_8(int64_t ap, int64_t bp) {
    NvStr* a = (NvStr*)(uintptr_t)ap; NvStr* b = (NvStr*)(uintptr_t)bp;
    if (a == b) return 1;
    if (!a || !b || a->len != b->len) return 0;
    return memcmp(a->data, b->data, (size_t)a->len) == 0 ? 1 : 0;
}

int64_t nv_rt_9(int64_t ap, int64_t bp) {
    NvStr* a = (NvStr*)(uintptr_t)ap; NvStr* b = (NvStr*)(uintptr_t)bp;
    int64_t la = a ? a->len : 0, lb = b ? b->len : 0, tot = la + lb;
    NvStr* r = (NvStr*)(uintptr_t)nv_rt_0(tot + 9);
    r->len = tot;
    if (la > 0) memcpy(r->data, a->data, (size_t)la);
    if (lb > 0) memcpy(r->data + la, b->data, (size_t)lb);
    r->data[tot] = 0;
    return (int64_t)(uintptr_t)r;
}

int64_t nv_rt_10(int64_t sp, int64_t start, int64_t end) {
    NvStr* s = (NvStr*)(uintptr_t)sp;
    int64_t slen = s ? s->len : 0;
    if (start < 0) start = 0;
    if (start > slen) start = slen;
    if (end < start) end = start;
    if (end > slen) end = slen;
    int64_t n = end - start;
    NvStr* r = (NvStr*)(uintptr_t)nv_rt_0(n + 9);
    r->len = n;
    if (n > 0) memcpy(r->data, s->data + start, (size_t)n);
    r->data[n] = 0;
    return (int64_t)(uintptr_t)r;
}

int64_t nv_rt_11(int64_t ch) {
    NvStr* r = (NvStr*)(uintptr_t)nv_rt_0(10);
    r->len = 1; r->data[0] = (uint8_t)ch; r->data[1] = 0;
    return (int64_t)(uintptr_t)r;
}

int64_t nv_rt_12(int64_t n) {
    char tmp[32]; int pos = 31; int neg = 0; uint64_t u;
    if (n == 0) { tmp[pos--] = '0'; } else {
        if (n < 0) { neg = 1; u = (uint64_t)(-(n + 1)) + 1ULL; } else { u = (uint64_t)n; }
        while (u > 0) { tmp[pos--] = (char)('0' + (u % 10ULL)); u /= 10ULL; }
        if (neg) tmp[pos--] = '-';
    }
    int64_t len = (int64_t)(31 - pos);
    NvStr* r = (NvStr*)(uintptr_t)nv_rt_0(len + 9);
    r->len = len; memcpy(r->data, tmp + pos + 1, (size_t)len); r->data[len] = 0;
    return (int64_t)(uintptr_t)r;
}

int64_t nv_rt_13(int64_t sp) {
    NvStr* s = (NvStr*)(uintptr_t)sp;
    if (!s) return 0;
    int64_t i = 0, n = s->len; int neg = 0; uint64_t acc = 0;
    while (i < n && (s->data[i] == ' ' || s->data[i] == '\t' || s->data[i] == '\r' || s->data[i] == '\n')) i++;
    if (i < n && s->data[i] == '-') { neg = 1; i++; }
    else if (i < n && s->data[i] == '+') { i++; }
    while (i < n && s->data[i] >= '0' && s->data[i] <= '9') { acc = acc * 10ULL + (uint64_t)(s->data[i] - '0'); i++; }
    return neg ? (int64_t)(0ULL - acc) : (int64_t)acc;
}

int64_t nv_rt_14(void) { return nv_rt_0(24); }
int64_t nv_rt_15(int64_t vp) { return ((NvVec*)(uintptr_t)vp)->len; }

int64_t nv_rt_16(int64_t vp, int64_t val) {
    NvVec* v = (NvVec*)(uintptr_t)vp;
    if (v->len >= v->cap) {
        int64_t ncap = v->cap == 0 ? 8 : v->cap * 2;
        int64_t* nd = (int64_t*)(uintptr_t)nv_rt_0(ncap * 8);
        if (v->len > 0) memcpy(nd, v->data, (size_t)v->len * 8u);
        v->data = nd; v->cap = ncap;
    }
    v->data[v->len++] = val;
    return 0;
}

int64_t nv_rt_17(int64_t vp) { NvVec* v = (NvVec*)(uintptr_t)vp; return v->len > 0 ? v->data[--v->len] : 0; }
int64_t nv_rt_18(int64_t vp, int64_t idx) { return ((NvVec*)(uintptr_t)vp)->data[idx]; }
int64_t nv_rt_19(int64_t vp, int64_t idx, int64_t val) { ((NvVec*)(uintptr_t)vp)->data[idx] = val; return 0; }

int64_t nv_rt_20(void) { return nv_rt_0(24); }
int64_t nv_rt_21(int64_t bp) { return ((NvBytes*)(uintptr_t)bp)->len; }

int64_t nv_rt_22(int64_t bp, int64_t val) {
    NvBytes* b = (NvBytes*)(uintptr_t)bp;
    if (b->len >= b->cap) {
        int64_t ncap = b->cap == 0 ? 16 : b->cap * 2;
        uint8_t* nd = (uint8_t*)(uintptr_t)nv_rt_0(ncap);
        if (b->len > 0) memcpy(nd, b->data, (size_t)b->len);
        b->data = nd; b->cap = ncap;
    }
    b->data[b->len++] = (uint8_t)val;
    return 0;
}

int64_t nv_rt_23(int64_t bp, int64_t idx) { return (int64_t)((NvBytes*)(uintptr_t)bp)->data[idx]; }
int64_t nv_rt_24(int64_t bp, int64_t idx, int64_t val) { ((NvBytes*)(uintptr_t)bp)->data[idx] = (uint8_t)val; return 0; }

int64_t nv_rt_25(int64_t dp, int64_t sp) {
    NvBytes* src = (NvBytes*)(uintptr_t)sp;
    for (int64_t i = 0; i < src->len; i++) nv_rt_22(dp, (int64_t)src->data[i]);
    return 0;
}

int64_t nv_rt_26(int64_t bp) {
    NvBytes* b = (NvBytes*)(uintptr_t)bp;
    NvStr* r = (NvStr*)(uintptr_t)nv_rt_0(b->len + 9);
    r->len = b->len;
    if (b->len > 0) memcpy(r->data, b->data, (size_t)b->len);
    r->data[b->len] = 0;
    return (int64_t)(uintptr_t)r;
}

int64_t nv_rt_27(int64_t pp) {
    NvStr* p = (NvStr*)(uintptr_t)pp;
    FILE* f = fopen((const char*)p->data, "rb");
    if (f) { fclose(f); return 1; }
    return 0;
}

int64_t nv_rt_28(int64_t pp) {
    NvStr* p = (NvStr*)(uintptr_t)pp;
    FILE* f = fopen((const char*)p->data, "rb");
    if (!f) exit(1);
    fseek(f, 0, SEEK_END);
    long sz = ftell(f); if (sz < 0) sz = 0;
    fseek(f, 0, SEEK_SET);
    NvStr* r = (NvStr*)(uintptr_t)nv_rt_0((int64_t)sz + 9);
    r->len = (int64_t)sz;
    if (sz > 0) { size_t rd = fread(r->data, 1, (size_t)sz, f); (void)rd; }
    r->data[sz] = 0;
    fclose(f);
    return (int64_t)(uintptr_t)r;
}

int64_t nv_rt_29(int64_t pp, int64_t sp) {
    NvStr* p = (NvStr*)(uintptr_t)pp; NvStr* s = (NvStr*)(uintptr_t)sp;
    FILE* f = fopen((const char*)p->data, "wb");
    if (!f) return 0;
    if (s && s->len > 0) fwrite(s->data, 1, (size_t)s->len, f);
    fclose(f); return 1;
}

int64_t nv_rt_30(int64_t pp, int64_t bp) {
    NvStr* p = (NvStr*)(uintptr_t)pp; NvBytes* b = (NvBytes*)(uintptr_t)bp;
    FILE* f = fopen((const char*)p->data, "wb");
    if (!f) return 0;
    if (b && b->len > 0) fwrite(b->data, 1, (size_t)b->len, f);
    fclose(f); return 1;
}

int64_t nv_rt_31(void) { return g_args; }
int64_t nv_rt_32(int64_t vp) { g_args = vp; return 0; }
int64_t nv_rt_33(int64_t code) { exit((int)code); return 0; }

int64_t nv_rt_34(void) {
#ifdef _WIN32
    return (int64_t)GetTickCount64();
#else
    struct timespec ts; clock_gettime(CLOCK_MONOTONIC, &ts);
    return (int64_t)ts.tv_sec * 1000LL + (int64_t)(ts.tv_nsec / 1000000L);
#endif
}

int64_t nv_rt_35(int64_t bp, int64_t entry_off) {
    NvBytes* b = (NvBytes*)(uintptr_t)bp;
    size_t sz = (b && b->len > 0) ? (size_t)b->len : 1u;
#if defined(_WIN32) && defined(_M_X64)
    static const uint8_t tramp[20] = { 0x41,0x57, 0x49,0x89,0xCF, 0x48,0x83,0xEC,0x20, 0xFF,0xD2, 0x48,0x83,0xC4,0x20, 0x41,0x5F, 0xC3, 0x90,0x90 };
    uint8_t* mem = (uint8_t*)VirtualAlloc(NULL, sz + 32u, MEM_COMMIT | MEM_RESERVE, PAGE_EXECUTE_READWRITE);
    if (!mem) exit(1);
    memcpy(mem, tramp, 20u);
    if (b && b->len > 0) memcpy(mem + 32u, b->data, (size_t)b->len);
    typedef int64_t (*TrampFn)(void*, void*);
    int64_t ret = ((TrampFn)(uintptr_t)mem)(g_rt_table, mem + 32u + (size_t)entry_off);
    VirtualFree(mem, 0, MEM_RELEASE);
    return ret;
#elif (defined(__linux__) || defined(__FreeBSD__)) && defined(__x86_64__)
    static const uint8_t tramp[12] = { 0x41,0x57, 0x49,0x89,0xFF, 0xFF,0xD6, 0x41,0x5F, 0xC3, 0x90,0x90 };
    uint8_t* mem = (uint8_t*)mmap(NULL, sz + 32u, PROT_READ|PROT_WRITE|PROT_EXEC, MAP_PRIVATE|MAP_ANONYMOUS, -1, 0);
    if (mem == MAP_FAILED) exit(1);
    memcpy(mem, tramp, 12u);
    if (b && b->len > 0) memcpy(mem + 32u, b->data, (size_t)b->len);
    typedef int64_t (*TrampFn)(void*, void*);
    int64_t ret = ((TrampFn)(uintptr_t)mem)(g_rt_table, mem + 32u + (size_t)entry_off);
    munmap(mem, sz + 32u);
    return ret;
#else
    (void)sz; (void)entry_off;
    fprintf(stderr, "jit_exec is not supported on this target\n");
    exit(1);
    return 0;
#endif
}

int64_t nv_rt_36(void) { return g_heap_bytes; }

int64_t nv_rt_37(int64_t n) {
    char tmp[32]; int pos = 31; uint64_t u = (uint64_t)n;
    if (u == 0) { tmp[pos--] = '0'; } else { while (u > 0) { tmp[pos--] = (char)('0' + (u % 10ULL)); u /= 10ULL; } }
    int64_t len = (int64_t)(31 - pos);
    NvStr* r = (NvStr*)(uintptr_t)nv_rt_0(len + 9);
    r->len = len; memcpy(r->data, tmp + pos + 1, (size_t)len); r->data[len] = 0;
    return (int64_t)(uintptr_t)r;
}

int64_t nv_rt_38(int64_t cond, int64_t msg) {
    if (!cond) { nv_rt_3(msg); exit(1); }
    return 0;
}

int64_t nv_rt_39(void) {
    if (g_mark_sp >= g_mark_cap) {
        int64_t ncap = g_mark_cap == 0 ? 256 : g_mark_cap * 2;
        NvArenaMark* nm = (NvArenaMark*)realloc(g_marks, (size_t)ncap * sizeof(NvArenaMark));
        if (!nm) exit(1);
        g_marks = nm; g_mark_cap = ncap;
    }
    int64_t id = g_mark_sp++;
    g_marks[id].slab = g_slab; g_marks[id].cur = g_bump_cur; g_marks[id].end = g_bump_end; g_marks[id].live = g_live_bytes;
    return id;
}

int64_t nv_rt_40(int64_t mid) {
    if (mid < 0 || mid >= g_mark_sp) return 0;
    NvArenaMark mk = g_marks[mid];
    g_mark_sp = mid;
    int popped = 0;
    while (g_slab && g_slab != mk.slab) { NvSlab* prev = g_slab->prev; free(g_slab); g_slab = prev; popped = 1; }
    if (mk.cur) {
        uint8_t* zend = popped ? mk.end : g_bump_cur;
        if (zend > mk.cur) memset(mk.cur, 0, (size_t)(zend - mk.cur));
    }
    g_bump_cur = mk.cur; g_bump_end = mk.end; g_live_bytes = mk.live;
    return 0;
}

int64_t nv_rt_41(void) { return g_live_bytes; }

void nv_init_rt(int argc, char** argv) {
#ifdef _WIN32
    _setmode(_fileno(stdout), _O_BINARY);
    _setmode(_fileno(stderr), _O_BINARY);
#endif
    void* tbl[42] = {
        (void*)(uintptr_t)nv_rt_0,  (void*)(uintptr_t)nv_rt_1,  (void*)(uintptr_t)nv_rt_2,
        (void*)(uintptr_t)nv_rt_3,  (void*)(uintptr_t)nv_rt_4,  (void*)(uintptr_t)nv_rt_5,
        (void*)(uintptr_t)nv_rt_6,  (void*)(uintptr_t)nv_rt_7,  (void*)(uintptr_t)nv_rt_8,
        (void*)(uintptr_t)nv_rt_9,  (void*)(uintptr_t)nv_rt_10, (void*)(uintptr_t)nv_rt_11,
        (void*)(uintptr_t)nv_rt_12, (void*)(uintptr_t)nv_rt_13, (void*)(uintptr_t)nv_rt_14,
        (void*)(uintptr_t)nv_rt_15, (void*)(uintptr_t)nv_rt_16, (void*)(uintptr_t)nv_rt_17,
        (void*)(uintptr_t)nv_rt_18, (void*)(uintptr_t)nv_rt_19, (void*)(uintptr_t)nv_rt_20,
        (void*)(uintptr_t)nv_rt_21, (void*)(uintptr_t)nv_rt_22, (void*)(uintptr_t)nv_rt_23,
        (void*)(uintptr_t)nv_rt_24, (void*)(uintptr_t)nv_rt_25, (void*)(uintptr_t)nv_rt_26,
        (void*)(uintptr_t)nv_rt_27, (void*)(uintptr_t)nv_rt_28, (void*)(uintptr_t)nv_rt_29,
        (void*)(uintptr_t)nv_rt_30, (void*)(uintptr_t)nv_rt_31, (void*)(uintptr_t)nv_rt_32,
        (void*)(uintptr_t)nv_rt_33, (void*)(uintptr_t)nv_rt_34, (void*)(uintptr_t)nv_rt_35,
        (void*)(uintptr_t)nv_rt_36, (void*)(uintptr_t)nv_rt_37, (void*)(uintptr_t)nv_rt_38,
        (void*)(uintptr_t)nv_rt_39, (void*)(uintptr_t)nv_rt_40, (void*)(uintptr_t)nv_rt_41
    };
    memcpy(g_rt_table, tbl, sizeof(g_rt_table));
    g_args = nv_rt_14();
    for (int i = 0; i < argc; i++) {
        size_t l = strlen(argv[i]);
        NvStr* s = (NvStr*)(uintptr_t)nv_rt_0((int64_t)l + 9);
        s->len = (int64_t)l;
        if (l > 0) memcpy(s->data, argv[i], l);
        s->data[l] = 0;
        nv_rt_16(g_args, (int64_t)(uintptr_t)s);
    }
}
