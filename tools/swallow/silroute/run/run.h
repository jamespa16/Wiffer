// The host's C library, and stdout as a function: Swift sees no macros of variables.
#include "../../../../hosttest/host.h"
static inline FILE *slwStdout(void) { return stdout; }
static inline FILE *slwStderr(void) { return stderr; }
