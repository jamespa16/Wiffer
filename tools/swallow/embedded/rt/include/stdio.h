#pragma once
#include <stdarg.h>
#include <stddef.h>
typedef struct FILE FILE;
extern FILE *stdout, *stderr;
int printf(const char *, ...); int fprintf(FILE *, const char *, ...); int vfprintf(FILE *, const char *, va_list);
int puts(const char *); int fputs(const char *, FILE *); int putchar(int); int putchar_unlocked(int); int fputc(int, FILE *); int putc(int, FILE *);
int fflush(FILE *); size_t fwrite(const void *, size_t, size_t, FILE *);
