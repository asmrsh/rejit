# src/rejit.s — Pure x86_64 Linux GAS Regex-to-Native-x86_64 JIT Compiler
# Powered by `jit` (W^X executable memory emitter). Zero libc, strict System V ABI.

.include "gas-macros/equ.inc"
.include "gas-macros/elf.inc"

.equ SYS_MMAP,          9
.equ SYS_MUNMAP,        11
.equ PROT_RW,           3
.equ MAP_FLAGS,         0x22
.equ REJIT_PAGE_SIZE,   4096
.equ EINVAL_NEG,        -22

# RejitHandle layout (4096 bytes):
#   +0:    jit_ptr     (8B)
#   +8:    anchored    (8B: 1 if starts with '^', else 0)
#   +16:   code_size   (8B)
#   +24:   ntokens     (8B)
#   +64:   tokens      (64 * 8B = 512B; each token: +0 u16 bmap_idx, +2 u8 quant, +3 u8 kind)
#   +576:  bitmaps     (64 * 32B = 2048B; 256-bit char class table per token)
gas_equ RH_, "JIT, 0", "ANCHORED, 8", "CODE_SIZE, 16", "NTOKENS, 24", "FN_PTR, 32", "TOKENS, 64"
.equ RH_BITMAPS,        576
.equ MAX_TOKENS,        64

.equ TOK_CHAR,          0
.equ TOK_END_ANCHOR,    1

gas_enum Q_, 0, ONCE, OPT, STAR, PLUS

.section .rodata
# Tiny x86_64 instruction byte snippets emitted into JIT buffer:
sn_load_chk:    .byte 0x0F, 0xB6, 0x07, 0x84, 0xC0             # movzbl (%rdi), %eax; testb %al, %al
sn_btq_rsi:     .byte 0x48, 0x0F, 0xA3, 0x86                   # btq %rax, disp32(%rsi)  [+4B disp32]
sn_inc_rdi:     .byte 0x48, 0xFF, 0xC7                         # incq %rdi
sn_dec_rdi:     .byte 0x48, 0xFF, 0xCF                         # decq %rdi
sn_ret0:        .byte 0x31, 0xC0, 0xC3                         # xorl %eax, %eax; ret
sn_ret1:        .byte 0xB8, 0x01, 0x00, 0x00, 0x00, 0xC3       # movl $1, %eax; ret
sn_cmp_nul:     .byte 0x80, 0x3F, 0x00                         # cmpb $0, (%rdi)
sn_push_rbx:    .byte 0x53, 0x48, 0x89, 0xFB                   # pushq %rbx; movq %rdi, %rbx
sn_cmp_rbx:     .byte 0x48, 0x39, 0xDF                         # cmpq %rbx, %rdi
sn_test_eax:    .byte 0x85, 0xC0                               # testl %eax, %eax
sn_pop_ret:     .byte 0x5B, 0xC3                               # popq %rbx; ret
sn_pop_ret0:    .byte 0x5B, 0x31, 0xC0, 0xC3                   # popq %rbx; xorl %eax, %eax; ret

.section .text

# Internal: rejit_bmap_set(rdi=bmap32, rsi=byte_val)
rejit_bmap_set:
    movq  %rsi, %rcx
    andq  $255, %rcx
    btsq  %rcx, (%rdi)
    ret

# Internal: rejit_bmap_set_range(rdi=bmap32, rsi=lo, rdx=hi)
rejit_bmap_set_range:
    pushq %r12
    pushq %r13
    pushq %r14
    movq  %rdi, %r12
    movq  %rsi, %r13
    movq  %rdx, %r14
.Lrbsr_l:
    cmpq  %r14, %r13
    jg    .Lrbsr_done
    movq  %r12, %rdi
    movq  %r13, %rsi
    call  rejit_bmap_set
    incq  %r13
    jmp   .Lrbsr_l
.Lrbsr_done:
    popq  %r14
    popq  %r13
    popq  %r12
    ret

# Internal: rejit_bmap_invert(rdi=bmap32) — inverts bits 1..255 (bit 0 stays 0)
rejit_bmap_invert:
    notq  0(%rdi)
    notq  8(%rdi)
    notq  16(%rdi)
    notq  24(%rdi)
    andq  $-2, 0(%rdi)          # clear bit 0 (NUL never matches)
    ret

# Internal: rejit_bmap_fill_escape(rdi=bmap32, rsi=ch)
rejit_bmap_fill_escape:
    pushq %r12
    movq  %rdi, %r12
    cmpb  $'d', %sil
    je    .Lrfe_d
    cmpb  $'w', %sil
    je    .Lrfe_w
    cmpb  $'s', %sil
    je    .Lrfe_s
    # Literal escaped char
    movq  %r12, %rdi
    call  rejit_bmap_set
    jmp   .Lrfe_done
.Lrfe_d:
    movq  %r12, %rdi
    movq  $'0', %rsi
    movq  $'9', %rdx
    call  rejit_bmap_set_range
    jmp   .Lrfe_done
.Lrfe_w:
    movq  %r12, %rdi
    movq  $'0', %rsi
    movq  $'9', %rdx
    call  rejit_bmap_set_range
    movq  %r12, %rdi
    movq  $'A', %rsi
    movq  $'Z', %rdx
    call  rejit_bmap_set_range
    movq  %r12, %rdi
    movq  $'a', %rsi
    movq  $'z', %rdx
    call  rejit_bmap_set_range
    movq  %r12, %rdi
    movq  $'_', %rsi
    call  rejit_bmap_set
    jmp   .Lrfe_done
.Lrfe_s:
    movq  %r12, %rdi
    movq  $' ', %rsi
    call  rejit_bmap_set
    movq  %r12, %rdi
    movq  $9, %rsi
    call  rejit_bmap_set
    movq  %r12, %rdi
    movq  $10, %rsi
    call  rejit_bmap_set
    movq  %r12, %rdi
    movq  $13, %rsi
    call  rejit_bmap_set
.Lrfe_done:
    popq  %r12
    ret

# Internal: rejit_emit_call_rel32(rdi=jit) -> rax=patch_pos
rejit_emit_call_rel32:
    pushq %r12
    movq  %rdi, %r12
    movq  $0xE8, %rsi           # call rel32
    call  jit_emit_u8
    movq  %r12, %rdi
    call  jit_pos
    pushq %rax
    movq  %r12, %rdi
    xorq  %rsi, %rsi
    call  jit_emit_u32
    popq  %rax
    popq  %r12
    ret

# Internal: rejit_emit_test_char(rdi=jit, rsi=disp32) -> emits:
#   movzbl (%rdi), %eax; testb %al, %al; jz +fail; btq %rax, disp32(%rsi); jnc +fail
# Returns rax=pos of first jz rel32, rdx=pos of second jnc rel32
rejit_emit_test_char:
    pushq %r12
    pushq %r13
    pushq %r14
    movq  %rdi, %r12            # jit
    movq  %rsi, %r13            # disp32

    movq  %r12, %rdi
    leaq  sn_load_chk(%rip), %rsi
    movq  $5, %rdx
    call  jit_emit_bytes

    movq  %r12, %rdi
    movq  $0x84, %rsi           # jz rel32
    call  jit_jcc_rel32
    movq  %rax, %r14            # jz patch pos

    movq  %r12, %rdi
    leaq  sn_btq_rsi(%rip), %rsi
    movq  $4, %rdx
    call  jit_emit_bytes

    movq  %r12, %rdi
    movq  %r13, %rsi
    call  jit_emit_u32

    movq  %r12, %rdi
    movq  $0x83, %rsi           # jnc (jae) rel32
    call  jit_jcc_rel32
    movq  %rax, %rdx            # jnc patch pos
    movq  %r14, %rax            # jz patch pos

    popq  %r14
    popq  %r13
    popq  %r12
    ret

# rejit_compile(rdi=pattern_cstr) -> rax = handle (or 0 on error)
.gas_comdat rejit_compile
.globl rejit_compile
rejit_compile:
    pushq %rbp
    movq  %rsp, %rbp
    pushq %rbx
    pushq %r12
    pushq %r13
    pushq %r14
    pushq %r15
    subq  $40, %rsp             # local scratch slots

    testq %rdi, %rdi
    jz    .Lrc_fail
    movq  %rdi, %r12            # pattern cursor

    # Allocate 4KB RejitHandle via mmap
    movq  $SYS_MMAP, %rax
    xorq  %rdi, %rdi
    movq  $REJIT_PAGE_SIZE, %rsi
    movq  $PROT_RW, %rdx
    movq  $MAP_FLAGS, %r10
    movq  $-1, %r8
    xorq  %r9, %r9
    syscall
    cmpq  $-4095, %rax
    jae   .Lrc_fail
    movq  %rax, %r13            # handle

    # Check leading '^'
    cmpb  $'^', (%r12)
    jne   .Lrc_parse_init
    movq  $1, RH_ANCHORED(%r13)
    incq  %r12

.Lrc_parse_init:
    xorq  %r14, %r14            # ntokens = 0

.Lrc_parse_loop:
    movzbl (%r12), %eax
    testb %al, %al
    jz    .Lrc_parse_done
    cmpq  $MAX_TOKENS, %r14
    jae   .Lrc_free_fail

    # Compute token ptr = &handle->tokens[r14], bmap ptr = &handle->bitmaps[r14*32]
    leaq  RH_TOKENS(%r13,%r14,8), %r15
    movq  %r14, %rbx
    shlq  $5, %rbx
    leaq  RH_BITMAPS(%r13,%rbx,1), %rbx
    movw  %r14w, 0(%r15)
    movb  $Q_ONCE, 2(%r15)
    movb  $TOK_CHAR, 3(%r15)

    cmpb  $'$', %al
    je    .Lrc_tok_end
    cmpb  $'.', %al
    je    .Lrc_tok_dot
    cmpb  $'\\', %al
    je    .Lrc_tok_esc
    cmpb  $'[', %al
    je    .Lrc_tok_cls

    # Plain literal
    movq  %rbx, %rdi
    movq  %rax, %rsi
    call  rejit_bmap_set
    incq  %r12
    jmp   .Lrc_check_quant

.Lrc_tok_end:
    movb  $TOK_END_ANCHOR, 3(%r15)
    incq  %r12
    incq  %r14
    jmp   .Lrc_parse_loop

.Lrc_tok_dot:
    # All bytes 1..255
    movq  %rbx, %rdi
    call  rejit_bmap_invert
    incq  %r12
    jmp   .Lrc_check_quant

.Lrc_tok_esc:
    incq  %r12
    movzbl (%r12), %esi
    testb %sil, %sil
    jz    .Lrc_free_fail
    movq  %rbx, %rdi
    call  rejit_bmap_fill_escape
    incq  %r12
    jmp   .Lrc_check_quant

.Lrc_tok_cls:
    incq  %r12                  # skip '['
    movq  $0, 0(%rsp)           # negated = 0
    cmpb  $'^', (%r12)
    jne   .Lrc_cls_loop
    movq  $1, 0(%rsp)
    incq  %r12
.Lrc_cls_loop:
    movzbl (%r12), %eax
    testb %al, %al
    jz    .Lrc_free_fail        # unclosed '['
    cmpb  $']', %al
    je    .Lrc_cls_end
    # Check range c1-c2
    cmpb  $'-', 1(%r12)
    jne   .Lrc_cls_single
    movzbl 2(%r12), %edx
    cmpb  $']', %dl
    je    .Lrc_cls_single
    testb %dl, %dl
    jz    .Lrc_free_fail
    movq  %rbx, %rdi
    movq  %rax, %rsi
    call  rejit_bmap_set_range
    addq  $3, %r12
    jmp   .Lrc_cls_loop
.Lrc_cls_single:
    movq  %rbx, %rdi
    movq  %rax, %rsi
    call  rejit_bmap_set
    incq  %r12
    jmp   .Lrc_cls_loop
.Lrc_cls_end:
    incq  %r12                  # skip ']'
    cmpq  $0, 0(%rsp)
    je    .Lrc_check_quant
    movq  %rbx, %rdi
    call  rejit_bmap_invert

.Lrc_check_quant:
    movzbl (%r12), %eax
    cmpb  $'?', %al
    je    .Lrc_q_opt
    cmpb  $'*', %al
    je    .Lrc_q_star
    cmpb  $'+', %al
    je    .Lrc_q_plus
    jmp   .Lrc_tok_next
.Lrc_q_opt:
    movb  $Q_OPT, 2(%r15)
    incq  %r12
    jmp   .Lrc_tok_next
.Lrc_q_star:
    movb  $Q_STAR, 2(%r15)
    incq  %r12
    jmp   .Lrc_tok_next
.Lrc_q_plus:
    movb  $Q_PLUS, 2(%r15)
    incq  %r12
.Lrc_tok_next:
    incq  %r14
    jmp   .Lrc_parse_loop

.Lrc_parse_done:
    movq  %r14, RH_NTOKENS(%r13)

    # Create JIT executable code buffer (4096 bytes)
    movq  $4096, %rdi
    call  jit_create
    testq %rax, %rax
    jz    .Lrc_free_fail
    movq  %rax, RH_JIT(%r13)
    movq  %rax, %r12            # r12 = jit

    # Emit native x86_64 code for each token i = 0 .. ntokens-1
    xorq  %rbx, %rbx            # i = 0
.Lrc_emit_loop:
    cmpq  %r14, %rbx
    jae   .Lrc_emit_accept

    leaq  RH_TOKENS(%r13,%rbx,8), %r15
    movzbl 3(%r15), %eax        # kind
    cmpb  $TOK_END_ANCHOR, %al
    je    .Lrc_em_end

    movzwl 0(%r15), %eax        # bmap_idx
    shlq  $5, %rax              # disp32 = bmap_idx * 32
    movq  %rax, 0(%rsp)         # save disp32

    movzbl 2(%r15), %eax        # quant
    cmpb  $Q_OPT, %al
    je    .Lrc_em_opt
    cmpb  $Q_STAR, %al
    je    .Lrc_em_star
    cmpb  $Q_PLUS, %al
    je    .Lrc_em_plus

    # ---- Q_ONCE: test char; on fail jump to ret0; inc rdi; fallthrough to next step ----
    movq  %r12, %rdi
    movq  0(%rsp), %rsi
    call  rejit_emit_test_char
    movq  %rax, 8(%rsp)         # jz patch
    movq  %rdx, 16(%rsp)        # jnc patch

    movq  %r12, %rdi
    leaq  sn_inc_rdi(%rip), %rsi
    movq  $3, %rdx
    call  jit_emit_bytes

    movq  %r12, %rdi
    call  jit_jmp_rel32
    movq  %rax, 24(%rsp)        # jmp next_step patch

    # fail block: xor eax,eax; ret
    movq  %r12, %rdi
    call  jit_pos
    movq  %rax, %r15
    movq  %r12, %rdi
    movq  8(%rsp), %rsi
    movq  %r15, %rdx
    call  jit_patch_rel32
    movq  %r12, %rdi
    movq  16(%rsp), %rsi
    movq  %r15, %rdx
    call  jit_patch_rel32

    movq  %r12, %rdi
    leaq  sn_ret0(%rip), %rsi
    movq  $3, %rdx
    call  jit_emit_bytes

    # patch jmp -> next_step (current pos)
    movq  %r12, %rdi
    call  jit_pos
    movq  %rax, %rdx
    movq  %r12, %rdi
    movq  24(%rsp), %rsi
    call  jit_patch_rel32
    jmp   .Lrc_em_next

.Lrc_em_end:
    # ---- TOK_END_ANCHOR ('$'): cmpb $0,(%rdi); je next; xor eax,eax; ret ----
    movq  %r12, %rdi
    leaq  sn_cmp_nul(%rip), %rsi
    movq  $3, %rdx
    call  jit_emit_bytes
    movq  %r12, %rdi
    movq  $0x84, %rsi           # je next_step
    call  jit_jcc_rel32
    movq  %rax, 8(%rsp)
    movq  %r12, %rdi
    leaq  sn_ret0(%rip), %rsi
    movq  $3, %rdx
    call  jit_emit_bytes
    movq  %r12, %rdi
    call  jit_pos
    movq  %rax, %rdx
    movq  %r12, %rdi
    movq  8(%rsp), %rsi
    call  jit_patch_rel32
    jmp   .Lrc_em_next

.Lrc_em_opt:
    # ---- Q_OPT ('?'): greedy try 1 (push rdi; inc rdi; call next; pop rdi; test eax; jnz ret) else fallthrough ----
    movq  %r12, %rdi
    movq  0(%rsp), %rsi
    call  rejit_emit_test_char
    movq  %rax, 8(%rsp)
    movq  %rdx, 16(%rsp)

    movq  %r12, %rdi
    movq  $0x57, %rsi           # pushq %rdi
    call  jit_emit_u8
    movq  %r12, %rdi
    leaq  sn_inc_rdi(%rip), %rsi
    movq  $3, %rdx
    call  jit_emit_bytes
    movq  %r12, %rdi
    call  rejit_emit_call_rel32
    movq  %rax, 24(%rsp)        # call next_step
    movq  %r12, %rdi
    movq  $0x5F, %rsi           # popq %rdi
    call  jit_emit_u8
    movq  %r12, %rdi
    leaq  sn_test_eax(%rip), %rsi
    movq  $2, %rdx
    call  jit_emit_bytes
    movq  %r12, %rdi
    movq  $0x84, %rsi           # jz try0 (next_step)
    call  jit_jcc_rel32
    movq  %rax, 32(%rsp)
    movq  %r12, %rdi
    movq  $0xC3, %rsi           # ret (eax == 1)
    call  jit_emit_u8

    # Patch jz, jnc, call, jz_try0 all to next_step!
    movq  %r12, %rdi
    call  jit_pos
    movq  %rax, %r15
    movq  %r12, %rdi
    movq  8(%rsp), %rsi
    movq  %r15, %rdx
    call  jit_patch_rel32
    movq  %r12, %rdi
    movq  16(%rsp), %rsi
    movq  %r15, %rdx
    call  jit_patch_rel32
    movq  %r12, %rdi
    movq  24(%rsp), %rsi
    movq  %r15, %rdx
    call  jit_patch_rel32
    movq  %r12, %rdi
    movq  32(%rsp), %rsi
    movq  %r15, %rdx
    call  jit_patch_rel32
    jmp   .Lrc_em_next

.Lrc_em_plus:
    # ---- Q_PLUS ('+'): require 1 match first, then fall into Q_STAR greedy backtrack ----
    movq  %r12, %rdi
    movq  0(%rsp), %rsi
    call  rejit_emit_test_char
    movq  %rax, 8(%rsp)
    movq  %rdx, 16(%rsp)

    movq  %r12, %rdi
    leaq  sn_inc_rdi(%rip), %rsi
    movq  $3, %rdx
    call  jit_emit_bytes
    movq  %r12, %rdi
    call  jit_jmp_rel32
    movq  %rax, 24(%rsp)        # jmp star_body

    movq  %r12, %rdi
    call  jit_pos
    movq  %rax, %r15
    movq  %r12, %rdi
    movq  8(%rsp), %rsi
    movq  %r15, %rdx
    call  jit_patch_rel32
    movq  %r12, %rdi
    movq  16(%rsp), %rsi
    movq  %r15, %rdx
    call  jit_patch_rel32
    movq  %r12, %rdi
    leaq  sn_ret0(%rip), %rsi
    movq  $3, %rdx
    call  jit_emit_bytes

    movq  %r12, %rdi
    call  jit_pos
    movq  %rax, %rdx
    movq  %r12, %rdi
    movq  24(%rsp), %rsi
    call  jit_patch_rel32
    # fall through directly to Q_STAR!

.Lrc_em_star:
    # ---- Q_STAR ('*'): greedy scan + full backtracking ----
    movq  %r12, %rdi
    leaq  sn_push_rbx(%rip), %rsi
    movq  $4, %rdx              # pushq %rbx; movq %rdi, %rbx
    call  jit_emit_bytes

    # .Lscan:
    movq  %r12, %rdi
    call  jit_pos
    movq  %rax, 32(%rsp)        # scan_pos
    movq  %r12, %rdi
    movq  0(%rsp), %rsi
    call  rejit_emit_test_char
    movq  %rax, 8(%rsp)         # jz -> back
    movq  %rdx, 16(%rsp)        # jnc -> back
    movq  %r12, %rdi
    leaq  sn_inc_rdi(%rip), %rsi
    movq  $3, %rdx
    call  jit_emit_bytes
    movq  %r12, %rdi
    call  jit_jmp_rel32
    movq  %rax, %rsi
    movq  %r12, %rdi
    movq  32(%rsp), %rdx        # jmp scan_pos
    call  jit_patch_rel32

    # .Lback:
    movq  %r12, %rdi
    call  jit_pos
    movq  %rax, %r15            # back_pos
    movq  %r12, %rdi
    movq  8(%rsp), %rsi
    movq  %r15, %rdx
    call  jit_patch_rel32
    movq  %r12, %rdi
    movq  16(%rsp), %rsi
    movq  %r15, %rdx
    call  jit_patch_rel32

    movq  %r12, %rdi
    movq  $0x57, %rsi           # pushq %rdi
    call  jit_emit_u8
    movq  %r12, %rdi
    call  rejit_emit_call_rel32
    movq  %rax, 24(%rsp)        # call next_step
    movq  %r12, %rdi
    movq  $0x5F, %rsi           # popq %rdi
    call  jit_emit_u8
    movq  %r12, %rdi
    leaq  sn_test_eax(%rip), %rsi
    movq  $2, %rdx
    call  jit_emit_bytes
    movq  %r12, %rdi
    movq  $0x85, %rsi           # jnz ok
    call  jit_jcc_rel32
    movq  %rax, 8(%rsp)         # jnz ok patch

    movq  %r12, %rdi
    leaq  sn_cmp_rbx(%rip), %rsi
    movq  $3, %rdx              # cmpq %rbx, %rdi
    call  jit_emit_bytes
    movq  %r12, %rdi
    movq  $0x84, %rsi           # je fail
    call  jit_jcc_rel32
    movq  %rax, 16(%rsp)        # je fail patch

    movq  %r12, %rdi
    leaq  sn_dec_rdi(%rip), %rsi
    movq  $3, %rdx              # decq %rdi
    call  jit_emit_bytes
    movq  %r12, %rdi
    call  jit_jmp_rel32
    movq  %rax, %rsi
    movq  %r12, %rdi
    movq  %r15, %rdx            # jmp back_pos
    call  jit_patch_rel32

    # .Lok: popq %rbx; ret
    movq  %r12, %rdi
    call  jit_pos
    movq  %rax, %rdx
    movq  %r12, %rdi
    movq  8(%rsp), %rsi
    call  jit_patch_rel32
    movq  %r12, %rdi
    leaq  sn_pop_ret(%rip), %rsi
    movq  $2, %rdx
    call  jit_emit_bytes

    # .Lfail: popq %rbx; xorl %eax,%eax; ret
    movq  %r12, %rdi
    call  jit_pos
    movq  %rax, %rdx
    movq  %r12, %rdi
    movq  16(%rsp), %rsi
    call  jit_patch_rel32
    movq  %r12, %rdi
    leaq  sn_pop_ret0(%rip), %rsi
    movq  $4, %rdx
    call  jit_emit_bytes

    # Patch call -> next_step (current pos)
    movq  %r12, %rdi
    call  jit_pos
    movq  %rax, %rdx
    movq  %r12, %rdi
    movq  24(%rsp), %rsi
    call  jit_patch_rel32

.Lrc_em_next:
    incq  %rbx
    jmp   .Lrc_emit_loop

.Lrc_emit_accept:
    # Final accept state: movl $1, %eax; ret
    movq  %r12, %rdi
    leaq  sn_ret1(%rip), %rsi
    movq  $6, %rdx
    call  jit_emit_bytes

    movq  %r12, %rdi
    call  jit_pos
    movq  %rax, RH_CODE_SIZE(%r13)

    # Finalize W^X (PROT_READ | PROT_EXEC) -> returns fn_ptr in rax (or 0 on error)
    movq  %r12, %rdi
    call  jit_finalize
    testq %rax, %rax
    jz    .Lrc_free_jit
    movq  %rax, RH_FN_PTR(%r13)

    movq  %r13, %rax
    jmp   .Lrc_done

.Lrc_free_jit:
    movq  %r12, %rdi
    call  jit_destroy
.Lrc_free_fail:
    movq  $SYS_MUNMAP, %rax
    movq  %r13, %rdi
    movq  $REJIT_PAGE_SIZE, %rsi
    syscall
.Lrc_fail:
    xorq  %rax, %rax
.Lrc_done:
    addq  $40, %rsp
    popq  %r15
    popq  %r14
    popq  %r13
    popq  %r12
    popq  %rbx
    popq  %rbp
    ret

# rejit_match(rdi=handle, rsi=text_cstr) -> rax = 1 if matched, 0 otherwise
.gas_comdat rejit_match
.globl rejit_match
rejit_match:
    pushq %r12
    pushq %r13
    pushq %r14
    testq %rdi, %rdi
    jz    .Lrm_no
    testq %rsi, %rsi
    jz    .Lrm_no

    movq  %rdi, %r12            # handle
    movq  %rsi, %r13            # cur text ptr
    leaq  RH_BITMAPS(%r12), %r14

    cmpq  $0, RH_ANCHORED(%r12)
    je    .Lrm_unanchored

    # Anchored (^): invoke JIT code once at start of string
    movq  RH_FN_PTR(%r12), %rdi
    movq  %r13, %rsi
    movq  %r14, %rdx
    call  jit_call2
    jmp   .Lrm_done

.Lrm_unanchored:
    movq  RH_FN_PTR(%r12), %rdi
    movq  %r13, %rsi
    movq  %r14, %rdx
    call  jit_call2
    testq %rax, %rax
    jnz   .Lrm_done
    cmpb  $0, (%r13)
    je    .Lrm_no
    incq  %r13
    jmp   .Lrm_unanchored

.Lrm_no:
    xorq  %rax, %rax
.Lrm_done:
    popq  %r14
    popq  %r13
    popq  %r12
    ret

# rejit_code_size(rdi=handle) -> rax = emitted native x86_64 code bytes
.gas_comdat rejit_code_size
.globl rejit_code_size
rejit_code_size:
    testq %rdi, %rdi
    jz    .Lrcs_zero
    movq  RH_CODE_SIZE(%rdi), %rax
    ret
.Lrcs_zero:
    xorq  %rax, %rax
    ret

# rejit_destroy(rdi=handle) -> rax (0 ok, <0 err)
.gas_comdat rejit_destroy
.globl rejit_destroy
rejit_destroy:
    pushq %r12
    testq %rdi, %rdi
    jz    .Lrd_err
    movq  %rdi, %r12
    movq  RH_JIT(%r12), %rdi
    testq %rdi, %rdi
    jz    .Lrd_unmap
    call  jit_destroy
.Lrd_unmap:
    movq  $SYS_MUNMAP, %rax
    movq  %r12, %rdi
    movq  $REJIT_PAGE_SIZE, %rsi
    syscall
    xorq  %rax, %rax
    jmp   .Lrd_done
.Lrd_err:
    movq  $EINVAL_NEG, %rax
.Lrd_done:
    popq  %r12
    ret
