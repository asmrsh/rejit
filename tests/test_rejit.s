# tests/test_rejit.s — Comprehensive native x86_64 JIT regex test suite
.include "asmr-reuse/gas-macros/gas_push.inc"
.include "asmr-reuse/gas-macros/gas_pop.inc"
.include "asmr-reuse/std/std_exit.inc"
.include "rejit/rejit.inc"

.section .rodata
pat1:  .asciz "^hello\\s+\\w+!$"
s1_ok: .asciz "hello   asmr_42!"
s1_no: .asciz "hello world"

pat2:  .asciz "[a-z]+[0-9]+"
s2_ok: .asciz "prefix_abc987_suffix"
s2_no: .asciz "12345"

pat3:  .asciz "^a+a$"
s3_ok: .asciz "aaaa"
s3_no: .asciz "a"

pat4:  .asciz "^foo.?bar$"
s4_ok1: .asciz "foobar"
s4_ok2: .asciz "fooXbar"
s4_no:  .asciz "fooXYbar"

pat5:  .asciz "^[^0-9]+$"
s5_ok: .asciz "hello_world"
s5_no: .asciz "hello5world"

pat6:  .asciz ".*world$"
s6_ok: .asciz "abc world xyz world"
s6_no: .asciz "abc world!"

.section .text

# check_re(rdi=pat, rsi=str, rdx=expected) -> exits with code 1..99 on failure
check_re:
    gas_push r12, r13, r14
    movq  %rsi, %r12
    movq  %rdx, %r13

    call  rejit_compile
    testq %rax, %rax
    jz    .Lfail
    movq  %rax, %r14

    movq  %r14, %rdi
    call  rejit_code_size
    testq %rax, %rax
    jz    .Lfail

    movq  %r14, %rdi
    movq  %r12, %rsi
    call  rejit_match
    cmpq  %r13, %rax
    jne   .Lfail

    movq  %r14, %rdi
    call  rejit_destroy

    gas_pop r14, r13, r12
    ret

.macro check_case pattern, text, expected
    leaq  \pattern(%rip), %rdi
    leaq  \text(%rip), %rsi
    .if \expected
        movq  $\expected, %rdx
    .else
        xorq  %rdx, %rdx
    .endif
    call  check_re
.endm

.globl _start
_start:
    # 1. Anchored shorthand classes \s+ \w+
    check_case pat1, s1_ok, 1
    check_case pat1, s1_no, 0

    # 2. Unanchored character class ranges [a-z]+[0-9]+
    check_case pat2, s2_ok, 1
    check_case pat2, s2_no, 0

    # 3. Greedy backtracking ^a+a$
    check_case pat3, s3_ok, 1
    check_case pat3, s3_no, 0

    # 4. Wildcard + optional ^foo.?bar$
    check_case pat4, s4_ok1, 1
    check_case pat4, s4_ok2, 1
    check_case pat4, s4_no, 0

    # 5. Negated character class ^[^0-9]+$
    check_case pat5, s5_ok, 1
    check_case pat5, s5_no, 0

    # 6. Greedy star backtracking .*world$
    check_case pat6, s6_ok, 1
    check_case pat6, s6_no, 0

    std_exit $0

.Lfail:
    std_exit $1
