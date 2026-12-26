/* Newer firmware takes the right to change file owners away from root, and many Debian
 * package and service scripts stop at the first chown that fails. On such firmware
 * pandory-sysinit loads this library into every program: for root, a chown that isn't
 * permitted counts as done, and the file keeps its owner. It grants nothing.
 * Only syscall() and errno come from libc, so this runs with any glibc version. */
#include <errno.h>
#include <fcntl.h>
#include <sys/syscall.h>
#include <unistd.h>

static int done(long result) {
  if (result == -1 && errno == EPERM && syscall(SYS_geteuid32) == 0) return 0;
  return (int)result;
}
int chown(const char *path, uid_t u, gid_t g) { return done(syscall(SYS_chown32, path, u, g)); }
int lchown(const char *path, uid_t u, gid_t g) { return done(syscall(SYS_lchown32, path, u, g)); }
int fchown(int fd, uid_t u, gid_t g) { return done(syscall(SYS_fchown32, fd, u, g)); }
int fchownat(int dir, const char *path, uid_t u, gid_t g, int flags) {
  return done(syscall(SYS_fchownat, dir, path, u, g, flags));
}
