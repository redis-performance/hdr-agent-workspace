0000000000002940 <hdr_record_values.part.0>:
    2940:	mov    0x20(%rdi),%rcx
    2944:	mov    0x18(%rdi),%r9d
    2948:	mov    %rdx,%r8
    294b:	mov    0x10(%rdi),%eax
    294e:	or     %rsi,%rcx
    2951:	bsr    %rcx,%rcx
    2955:	sub    %r9d,%ecx
    2958:	mov    %ecx,%edx
    295a:	sub    %eax,%edx
    295c:	mov    %rsi,%rax
    295f:	sar    %cl,%rax
    2962:	add    $0x1,%edx
    2965:	mov    %r9d,%ecx
    2968:	sub    0x1c(%rdi),%eax
    296b:	shl    %cl,%edx
    296d:	mov    0x50(%rdi),%ecx
    2970:	add    %edx,%eax
    2972:	xor    %edx,%edx
    2974:	cmp    %ecx,%eax
    2976:	jb     2980 <hdr_record_values.part.0+0x40>
    2978:	mov    %edx,%eax
    297a:	ret
    297b:	nopl   0x0(%rax,%rax,1)
    2980:	mov    0x40(%rdi),%edx
    2983:	mov    0x60(%rdi),%r9
    2987:	test   %edx,%edx
    2989:	jne    29d0 <hdr_record_values.part.0+0x90>
    298b:	cltq
    298d:	lea    (%r9,%rax,8),%rax
    2991:	prefetcht0 (%rax)
    2994:	add    %r8,(%rax)
    2997:	add    %r8,0x58(%rdi)
    299b:	cmp    0x38(%rdi),%rsi
    299f:	jg     29b0 <hdr_record_values.part.0+0x70>
    29a1:	test   %rsi,%rsi
    29a4:	jne    29c0 <hdr_record_values.part.0+0x80>
    29a6:	mov    $0x1,%edx
    29ab:	mov    %edx,%eax
    29ad:	ret
    29ae:	xchg   %ax,%ax
    29b0:	mov    %rsi,0x38(%rdi)
    29b4:	jmp    29a1 <hdr_record_values.part.0+0x61>
    29b6:	cs nopw 0x0(%rax,%rax,1)
    29c0:	cmp    0x30(%rdi),%rsi
    29c4:	jge    29a6 <hdr_record_values.part.0+0x66>
    29c6:	mov    %rsi,0x30(%rdi)
    29ca:	jmp    29a6 <hdr_record_values.part.0+0x66>
    29cc:	nopl   0x0(%rax)
    29d0:	sub    %edx,%eax
    29d2:	js     29e0 <hdr_record_values.part.0+0xa0>
    29d4:	mov    %eax,%edx
    29d6:	sub    %ecx,%edx
    29d8:	cmp    %eax,%ecx
    29da:	cmovle %edx,%eax
    29dd:	jmp    298b <hdr_record_values.part.0+0x4b>
    29df:	nop
    29e0:	add    %ecx,%eax
    29e2:	jmp    298b <hdr_record_values.part.0+0x4b>
    29e4:	nop
    29e5:	data16 cs nopw 0x0(%rax,%rax,1)

00000000000037c0 <hdr_record_values>:
    37c0:	endbr64
    37c4:	test   %rsi,%rsi
    37c7:	js     37d8 <hdr_record_values+0x18>
    37c9:	cmp    %rsi,0x8(%rdi)
    37cd:	jl     37d8 <hdr_record_values+0x18>
    37cf:	jmp    2940 <hdr_record_values.part.0>
    37d4:	nopl   0x0(%rax)
    37d8:	xor    %eax,%eax
    37da:	ret
    37db:	nopl   0x0(%rax,%rax,1)

