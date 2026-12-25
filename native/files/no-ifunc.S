/* glibc picks its memchr and memcpy at startup through "indirect functions". In static
   programs over about 16 MB, ld records memchr's picker without its Thumb bit, and the
   program crashes before main. The console always has NEON, so go straight to the
   versions glibc would pick. */
    .syntax unified
    .arm
    .text
    .global memchr
    .type memchr, %function
memchr:
    b __memchr_neon
    .size memchr, . - memchr
    .global memcpy
    .type memcpy, %function
memcpy:
    b __memcpy_neon
    .size memcpy, . - memcpy
    .section .note.GNU-stack, "", %progbits
