package main

import (
	"bytes"
	"compress/zlib"
	"encoding/base64"
	"encoding/binary"
	"fmt"

	hdr "github.com/HdrHistogram/hdrhistogram-go"
)

func be32(v uint32) []byte { b := make([]byte, 4); binary.BigEndian.PutUint32(b, v); return b }
func be64(v uint64) []byte { b := make([]byte, 8); binary.BigEndian.PutUint64(b, v); return b }

func zz(v int64) []byte {
	u := (uint64(v) << 1) ^ uint64(v>>63)
	var out []byte
	for {
		b := byte(u & 0x7f)
		u >>= 7
		if u != 0 {
			out = append(out, b|0x80)
		} else {
			out = append(out, b)
			break
		}
	}
	return out
}

func wrap(payload []byte) []byte {
	var enc bytes.Buffer
	enc.Write(be32(0x1c849313)) // V2 encoding cookie | 0x10
	enc.Write(be32(uint32(len(payload))))
	enc.Write(be32(0))
	enc.Write(be32(3))
	enc.Write(be64(1))
	enc.Write(be64(1000))
	enc.Write(be64(0x3FF0000000000000))
	enc.Write(payload)
	var z bytes.Buffer
	w := zlib.NewWriter(&z)
	w.Write(enc.Bytes())
	w.Close()
	var out bytes.Buffer
	out.Write(be32(0x1c849314)) // V2 compressed cookie | 0x10
	out.Write(be32(uint32(z.Len())))
	out.Write(z.Bytes())
	return []byte(base64.StdEncoding.EncodeToString(out.Bytes()))
}

func try(name string, payload []byte) {
	b64 := wrap(payload)
	fmt.Printf("--- %s (payload % x)\n", name, payload)
	func() {
		defer func() {
			if r := recover(); r != nil {
				fmt.Printf("  Decode PANIC: %v\n", r)
			}
		}()
		h, err := hdr.Decode(b64)
		fmt.Printf("  Decode: err=%v total=%d\n", err, func() int64 { if h != nil { return h.TotalCount() }; return -1 }())
	}()
	func() {
		defer func() {
			if r := recover(); r != nil {
				fmt.Printf("  DecodePacked PANIC: %v\n", r)
			}
		}()
		p, err := hdr.DecodePacked(b64)
		fmt.Printf("  DecodePacked: err=%v total=%d\n", err, func() int64 { if p != nil { return p.TotalCount() }; return -1 }())
	}()
}

func main() { bomb() }
