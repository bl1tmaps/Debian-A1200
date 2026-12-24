#include <gnu/libc-version.h>
#include <stdio.h>
#include <sys/utsname.h>
#include <unistd.h>

int main(void)
{
    struct utsname u;
    uname(&u);
    printf("Hello from %s %s (%s)\n", u.sysname, u.release, u.machine);
    printf("glibc %s, %ld CPU cores, %d-bit pointers\n", gnu_get_libc_version(),
           sysconf(_SC_NPROCESSORS_ONLN), (int)sizeof(void *) * 8);
    return 0;
}
