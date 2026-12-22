// The build host's system calls for wbuild_host.swift: files, directories,
// child processes. lib/build itself never sees this header.
#ifndef WBUILD_HOST_H
#define WBUILD_HOST_H
#include <dirent.h>
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <spawn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <time.h>
#include <unistd.h>

extern char **environ;

/// 0 nothing there, 1 a file, 2 a directory, 3 something else.
static inline int wb_stat(const char *path, long *size) {
    struct stat st;
    if (stat(path, &st) != 0) return 0;
    *size = (long)st.st_size;
    return S_ISREG(st.st_mode) ? 1 : S_ISDIR(st.st_mode) ? 2 : 3;
}

/// The permission bits (-1: nothing there); a link's target, NUL-terminated, else "".
static inline int wb_lstat(const char *path, char *target, long room) {
    struct stat st;
    target[0] = 0;
    if (lstat(path, &st) != 0) return -1;
    if (S_ISLNK(st.st_mode)) {
        ssize_t n = readlink(path, target, (size_t)(room - 1));
        target[n > 0 ? n : 0] = 0;
    }
    return st.st_mode & 07777;
}

static inline void *wb_opendir(const char *path) { return opendir(path); }
static inline const char *wb_readdir(void *d) {
    struct dirent *e = readdir((DIR *)d);
    return e ? e->d_name : NULL;
}
static inline void wb_closedir(void *d) { closedir((DIR *)d); }

/// Start argv (looked up in PATH), its output and errors to two files (one
/// if the names are equal). The pid, or -1.
static inline int wb_spawn(char *const *argv, const char *out, const char *err) {
    posix_spawn_file_actions_t a;
    pid_t pid = -1;
    fflush(NULL);
    posix_spawn_file_actions_init(&a);
    posix_spawn_file_actions_addopen(&a, 0, "/dev/null", O_RDONLY, 0);
    posix_spawn_file_actions_addopen(&a, 1, out, O_WRONLY | O_CREAT | O_TRUNC, 0644);
    if (strcmp(out, err) == 0) posix_spawn_file_actions_adddup2(&a, 1, 2);
    else posix_spawn_file_actions_addopen(&a, 2, err, O_WRONLY | O_CREAT | O_TRUNC, 0644);
    int r = posix_spawnp(&pid, argv[0], &a, NULL, argv, environ);
    posix_spawn_file_actions_destroy(&a);
    return r == 0 ? (int)pid : -1;
}

/// Any child's pid (-1: none left), and its exit status or 128 + signal.
static inline int wb_wait(int *status) {
    int st = 0;
    pid_t pid;
    do { pid = waitpid(-1, &st, 0); } while (pid < 0 && errno == EINTR);
    if (pid > 0) *status = WIFEXITED(st) ? WEXITSTATUS(st) : 128 + (WIFSIGNALED(st) ? WTERMSIG(st) : 0);
    return (int)pid;
}

static inline long wb_millis(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (long)ts.tv_sec * 1000 + ts.tv_nsec / 1000000;
}

static inline long wb_physical_mb(void) {
    long pages = sysconf(_SC_PHYS_PAGES), size = sysconf(_SC_PAGESIZE);
    return pages > 0 && size > 0 ? (long)((unsigned long)pages / 1024 * (unsigned long)size / 1024) : 4096;
}

static inline FILE *wb_popen(const char *command) { return popen(command, "r"); }
static inline int wb_pclose(FILE *f) { return pclose(f); }
static inline int wb_mkdir(const char *path) { return mkdir(path, 0777); }
static inline int wb_unlink(const char *path) { return unlink(path); }
static inline void wb_put(const void *p, long n, int error) {
    fwrite(p, 1, (size_t)n, error ? stderr : stdout);
    fflush(error ? stderr : stdout);
}
#endif
