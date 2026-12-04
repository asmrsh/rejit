# tests/test_rejit.s — Comprehensive native x86_64 JIT regex test suite
.include "asmr-reuse/gas-macros/gas_push.inc"
.include "asmr-reuse/gas-macros/gas_pop.inc"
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

.globl _start
_start:
    # 1. Anchored shorthand classes \s+ \w+
    leaq  pat1(%rip), %rdi
    leaq  s1_ok(%rip), %rsi
    movq  $1, %rdx
    call  check_re

    leaq  pat1(%rip), %rdi
    leaq  s1_no(%rip), %rsi
    xorq  %rdx, %rdx
    call  check_re

    # 2. Unanchored character class ranges [a-z]+[0-9]+
    leaq  pat2(%rip), %rdi
    leaq  s2_ok(%rip), %rsi
    movq  $1, %rdx
    call  check_re

    leaq  pat2(%rip), %rdi
    leaq  s2_no(%rip), %rsi
    xorq  %rdx, %rdx
    call  check_re

    # 3. Greedy backtracking ^a+a$
    leaq  pat3(%rip), %rdi
    leaq  s3_ok(%rip), %rsi
    movq  $1, %rdx
    call  check_re

    leaq  pat3(%rip), %rdi
    leaq  s3_no(%rip), %rsi
    xorq  %rdx, %rdx
    call  check_re

    # 4. Wildcard + optional ^foo.?bar$
    leaq  pat4(%rip), %rdi
    leaq  s4_ok1(%rip), %rsi
    movq  $1, %rdx
    call  check_re

    leaq  pat4(%rip), %rdi
    leaq  s4_ok2(%rip), %rsi
    movq  $1, %rdx
    call  check_re

    leaq  pat4(%rip), %rdi
    leaq  s4_no(%rip), %rsi
    xorq  %rdx, %rdx
    call  check_re

    # 5. Negated character class ^[^0-9]+$
    leaq  pat5(%rip), %rdi
    leaq  s5_ok(%rip), %rsi
    movq  $1, %rdx
    call  check_re

    leaq  pat5(%rip), %rdi
    leaq  s5_no(%rip), %rsi
    xorq  %rdx, %rdx
    call  check_re

    # 6. Greedy star backtracking .*world$
    leaq  pat6(%rip), %rdi
    leaq  s6_ok(%rip), %rsi
    movq  $1, %rdx
    call  check_re

    leaq  pat6(%rip), %rdi
    leaq  s6_no(%rip), %rsi
    xorq  %rdx, %rdx
    call  check_re

    movq  $60, %rax
    xorq  %rdi, %rdi
    syscall

.Lfail:
    movq  $60, %rax
    movq  $1, %rdi
    syscall
