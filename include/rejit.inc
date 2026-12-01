.ifndef REJIT_INC
.equ REJIT_INC, 1

# API (Linux x86_64 System V ABI):
#   rejit_compile(rdi=pattern_cstr)          -> rax (rejit_handle or 0 on error)
#   rejit_match(rdi=handle, rsi=text_cstr)   -> rax (1 if matched, 0 if no match)
#   rejit_code_size(rdi=handle)              -> rax (emitted native x86_64 bytes)
#   rejit_destroy(rdi=handle)                -> rax (0 ok)
#
# Supported regex syntax (compiled directly to native x86_64 machine code):
#   literals, '.' (any non-NUL), '^' (start), '$' (end),
#   '\d' (0-9), '\w' (A-Za-z0-9_), '\s' (space/tab/cr/lf), '\<c>' (escaped literal),
#   '[a-z0-9]' / '[^...]' (character classes with ranges),
#   '?', '*', '+' (quantifiers on any atom).

.endif
