using System.Buffers.Binary;
using System.IO;
using System.IO.Compression;

namespace ROSurvivors.Windows;

// Evidence images favor encoding latency over file size. Input is straight BGRA,
// not premultiplied BGRA; all four channels are preserved without quantization.
public static class FastPng {
    private static readonly uint[] CrcTable=MakeCrcTable();
    public static byte[] Encode(byte[] bgra,int width,int height) {
        if(width<=0||height<=0||bgra.Length!=checked(width*height*4))
            throw new ArgumentException("Invalid BGRA image dimensions");
        using var output=new MemoryStream();
        output.Write(new byte[]{137,80,78,71,13,10,26,10});
        var header=new byte[13];
        BinaryPrimitives.WriteInt32BigEndian(header.AsSpan(0,4),width);
        BinaryPrimitives.WriteInt32BigEndian(header.AsSpan(4,4),height);
        header[8]=8;header[9]=6; // 8-bit RGBA, no interlacing.
        WriteChunk(output,"IHDR"u8,header);
        using var compressed=new MemoryStream();
        // Wuying battle frames spent 646 ms here while OCR ran concurrently.
        // Stored DEFLATE blocks retain exact pixels but avoid compression work
        // competing with OCR and game rendering on the latency-critical path.
        // This increases evidence size (about 9.1 MB at 1840x1234).
        using(var zlib=new ZLibStream(compressed,CompressionLevel.NoCompression,true)) {
            var row=new byte[checked(width*4+1)]; // PNG filter 0 (None).
            for(int y=0;y<height;y++) {
                int source=y*width*4;
                for(int x=0;x<width;x++) {
                    int s=source+x*4,d=1+x*4;
                    row[d]=bgra[s+2];row[d+1]=bgra[s+1];
                    row[d+2]=bgra[s];row[d+3]=bgra[s+3];
                }
                zlib.Write(row);
            }
        }
        WriteChunk(output,"IDAT"u8,compressed.ToArray());
        WriteChunk(output,"IEND"u8,ReadOnlySpan<byte>.Empty);
        return output.ToArray();
    }
    private static void WriteChunk(Stream output,ReadOnlySpan<byte> type,ReadOnlySpan<byte> data) {
        Span<byte> number=stackalloc byte[4];
        BinaryPrimitives.WriteInt32BigEndian(number,data.Length);output.Write(number);
        output.Write(type);output.Write(data);
        uint crc=0xffffffff;
        foreach(byte b in type)crc=CrcTable[(crc^b)&255]^(crc>>8);
        foreach(byte b in data)crc=CrcTable[(crc^b)&255]^(crc>>8);
        BinaryPrimitives.WriteUInt32BigEndian(number,crc^0xffffffff);output.Write(number);
    }
    private static uint[] MakeCrcTable() {
        var table=new uint[256];
        for(uint i=0;i<256;i++) {
            uint crc=i;
            for(int bit=0;bit<8;bit++)crc=(crc&1)!=0 ? 0xedb88320^(crc>>1):crc>>1;
            table[i]=crc;
        }
        return table;
    }
}
