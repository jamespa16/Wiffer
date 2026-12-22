#pragma once
#include <stddef.h>
void *malloc(size_t); void *calloc(size_t, size_t); void free(void *); int posix_memalign(void **, size_t, size_t); void *aligned_alloc(size_t, size_t);
void exit(int) __attribute__((noreturn)); void _exit(int) __attribute__((noreturn)); void abort(void) __attribute__((noreturn));
void arc4random_buf(void *, size_t);
