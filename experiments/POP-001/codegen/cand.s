00000000000036c0 <hdr_record_values>:
    36c0:	endbr64
    36c4:	mov    %rdx,%r8
    36c7:	xor    %r9d,%r9d
    36ca:	cmp    %rsi,0x8(%rdi)
    36ce:	jb     3703 <hdr_record_values+0x43>
    36d0:	mov    0x20(%rdi),%rcx
    36d4:	mov    0x18(%rdi),%r10d
    36d8:	mov    0x10(%rdi),%eax
    36db:	or     %rsi,%rcx
    36de:	bsr    %rcx,%rcx
    36e2:	sub    %r10d,%ecx
    36e5:	mov    %ecx,%edx
    36e7:	sub    %eax,%edx
    36e9:	mov    %rsi,%rax
    36ec:	sar    %cl,%rax
    36ef:	add    $0x1,%edx
    36f2:	mov    %r10d,%ecx
    36f5:	sub    0x1c(%rdi),%eax
    36f8:	shl    %cl,%edx
    36fa:	add    %edx,%eax
    36fc:	mov    0x50(%rdi),%edx
    36ff:	cmp    %edx,%eax
    3701:	jb     3710 <hdr_record_values+0x50>
    3703:	mov    %r9d,%eax
    3706:	ret
    3707:	nopw   0x0(%rax,%rax,1)
    3710:	mov    0x40(%rdi),%ecx
    3713:	mov    0x60(%rdi),%r9
    3717:	test   %ecx,%ecx
    3719:	jne    3760 <hdr_record_values+0xa0>
    371b:	cltq
    371d:	lea    (%r9,%rax,8),%rax
    3721:	prefetcht0 (%rax)
    3724:	add    %r8,(%rax)
    3727:	add    %r8,0x58(%rdi)
    372b:	cmp    0x38(%rdi),%rsi
    372f:	jg     3740 <hdr_record_values+0x80>
    3731:	test   %rsi,%rsi
    3734:	jne    3750 <hdr_record_values+0x90>
    3736:	mov    $0x1,%r9d
    373c:	mov    %r9d,%eax
    373f:	ret
    3740:	mov    %rsi,0x38(%rdi)
    3744:	jmp    3731 <hdr_record_values+0x71>
    3746:	cs nopw 0x0(%rax,%rax,1)
    3750:	cmp    0x30(%rdi),%rsi
    3754:	jge    3736 <hdr_record_values+0x76>
    3756:	mov    %rsi,0x30(%rdi)
    375a:	jmp    3736 <hdr_record_values+0x76>
    375c:	nopl   0x0(%rax)
    3760:	sub    %ecx,%eax
    3762:	js     376f <hdr_record_values+0xaf>
    3764:	mov    %eax,%ecx
    3766:	sub    %edx,%ecx
    3768:	cmp    %eax,%edx
    376a:	cmovle %ecx,%eax
    376d:	jmp    371b <hdr_record_values+0x5b>
    376f:	add    %edx,%eax
    3771:	jmp    371b <hdr_record_values+0x5b>
    3773:	xchg   %ax,%ax
    3775:	data16 cs nopw 0x0(%rax,%rax,1)

