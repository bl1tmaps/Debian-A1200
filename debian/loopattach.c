/* loopattach FILE      attach FILE read-write to a free loop device and print its name
 * loopattach -r LOOP   detach LOOP automatically once it is no longer mounted
 *
 * Newer firmware starts us as root without the right to write to other users' files, and the
 * stick may belong to user 1000. So the file is opened as its owner; the loop device then
 * keeps that open file. BusyBox's losetup can't do this. */
#define _GNU_SOURCE
#define _FILE_OFFSET_BITS 64   /* the image may be larger than 2 GB */
#include <errno.h>
#include <fcntl.h>
#include <linux/loop.h>
#include <stdio.h>
#include <string.h>
#include <sys/fsuid.h>
#include <sys/ioctl.h>
#include <sys/stat.h>
#include <unistd.h>

static int fail(const char *what) { fprintf(stderr, "loopattach: %s: %s\n", what, strerror(errno)); return 1; }

int main(int argc, char **argv) {
  struct loop_info64 info;
  if (argc == 3 && !strcmp(argv[1], "-r")) {
    int fd = open(argv[2], O_RDWR | O_CLOEXEC);
    if (fd < 0 || ioctl(fd, LOOP_GET_STATUS64, &info)) return fail(argv[2]);
    info.lo_flags |= LO_FLAGS_AUTOCLEAR;
    return ioctl(fd, LOOP_SET_STATUS64, &info) ? fail(argv[2]) : 0;
  }
  if (argc != 2) { fputs("usage: loopattach FILE | -r LOOP\n", stderr); return 64; }
  struct stat st;
  if (stat(argv[1], &st)) return fail(argv[1]);
  setfsgid(st.st_gid);
  setfsuid(st.st_uid);
  int file = open(argv[1], O_RDWR | O_CLOEXEC), saved = errno;
  setfsuid(0);
  setfsgid(0);
  errno = saved;
  if (file < 0) return fail(argv[1]);
  for (int i = 0; i < 64; i++) {
    char name[32];
    snprintf(name, sizeof name, "/dev/loop%d", i);
    int fd = open(name, O_RDWR | O_CLOEXEC);
    if (fd < 0) continue;
    if (!ioctl(fd, LOOP_SET_FD, file)) {
      memset(&info, 0, sizeof info);
      snprintf((char *)info.lo_file_name, sizeof info.lo_file_name, "%s", argv[1]);
      if (ioctl(fd, LOOP_SET_STATUS64, &info)) { fail(name); ioctl(fd, LOOP_CLR_FD, 0); return 1; }
      puts(name);
      return 0;
    }
    if (errno != EBUSY) fail(name);
    close(fd);
  }
  fputs("loopattach: no free loop device\n", stderr);
  return 1;
}
