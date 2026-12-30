// The host driver's libc surface (tools/wld/main.swift): file I/O and
// chmod. lib/wld itself never sees this header.
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
