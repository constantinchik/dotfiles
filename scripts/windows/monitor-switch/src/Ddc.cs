// Raw DDC/CI over NVIDIA's NvAPI I2C, so LG's alternate source address (0x50) can be used.
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Threading;

public static class Nv
{
    [DllImport("nvapi64.dll", EntryPoint = "nvapi_QueryInterface", CallingConvention = CallingConvention.Cdecl)]
    static extern IntPtr QueryInterface(uint id);

    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int InitD();
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int EnumGpusD([Out] IntPtr[] h, out int n);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int MaskD(IntPtr gpu, out uint mask);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int I2CD(IntPtr gpu, ref I2CInfo info);

    [StructLayout(LayoutKind.Sequential)]
    public struct I2CInfo
    {
        public uint version; public uint displayMask; public byte bIsDDCPort; public byte i2cDevAddress;
        public IntPtr pbI2cRegAddress; public uint regAddrSize; public IntPtr pbData; public uint cbSize;
        public uint i2cSpeed; public int i2cSpeedKhz; public byte portId; public uint bIsPortIdSet;
    }

    static T F<T>(uint id) where T : class
    {
        IntPtr p = QueryInterface(id);
        if (p == IntPtr.Zero) throw new Exception("NvAPI function 0x" + id.ToString("X8") + " not available");
        return Marshal.GetDelegateForFunctionPointer(p, typeof(T)) as T;
    }

    static bool inited;
    static I2CD i2cWrite, i2cRead;
    public static IntPtr[] Gpus;

    public static void Init()
    {
        if (inited) return;
        int r = F<InitD>(0x0150E828)();
        if (r != 0) throw new Exception("NvAPI_Initialize failed: " + r);
        IntPtr[] h = new IntPtr[64]; int n;
        r = F<EnumGpusD>(0xE5AC921F)(h, out n);
        if (r != 0) throw new Exception("NvAPI_EnumPhysicalGPUs failed: " + r);
        Gpus = new IntPtr[n]; Array.Copy(h, Gpus, n);
        i2cWrite = F<I2CD>(0xE812EB07); i2cRead = F<I2CD>(0x2FDE12C5);
        inited = true;
    }

    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int EdidD(IntPtr gpu, uint outputId, IntPtr edid);

    // The EDID the driver has cached for an output (no live I2C, so it can't come back torn).
    public static byte[] CachedEdid(IntPtr gpu, uint mask)
    {
        const int size = 4 + 256 + 4 + 4 + 4; // NV_EDID_V3
        IntPtr buf = Marshal.AllocHGlobal(size);
        try
        {
            for (int i = 0; i < size; i++) Marshal.WriteByte(buf, i, 0);
            Marshal.WriteInt32(buf, 0, size | (3 << 16));
            if (F<EdidD>(0x37D32E69)(gpu, mask, buf) != 0) return null;
            byte[] e = new byte[128];
            Marshal.Copy(buf + 4, e, 0, 128);
            return e;
        }
        catch { return null; }
        finally { Marshal.FreeHGlobal(buf); }
    }

    public static uint AllOutputs(IntPtr gpu) { uint m; int r = F<MaskD>(0x7D554F8E)(gpu, out m); return r == 0 ? m : 0; }
    public static uint ConnectedOutputs(IntPtr gpu) { uint m; int r = F<MaskD>(0x1730BFC9)(gpu, out m); return r == 0 ? m : 0; }

    static int Xfer(bool write, IntPtr gpu, uint mask, byte dev, byte[] reg, byte[] data)
    {
        GCHandle hr = GCHandle.Alloc(reg ?? new byte[1], GCHandleType.Pinned);
        GCHandle hd = GCHandle.Alloc(data, GCHandleType.Pinned);
        try
        {
            I2CInfo i = new I2CInfo();
            i.version = (uint)Marshal.SizeOf(typeof(I2CInfo)) | (3u << 16);
            i.displayMask = mask; i.bIsDDCPort = 1; i.i2cDevAddress = dev;
            i.pbI2cRegAddress = reg == null ? IntPtr.Zero : hr.AddrOfPinnedObject();
            i.regAddrSize = reg == null ? 0u : (uint)reg.Length;
            i.pbData = hd.AddrOfPinnedObject(); i.cbSize = (uint)data.Length;
            i.i2cSpeed = 0xFFFF; i.i2cSpeedKhz = 0;
            return write ? i2cWrite(gpu, ref i) : i2cRead(gpu, ref i);
        }
        finally { hr.Free(); hd.Free(); }
    }
    public static int Write(IntPtr gpu, uint mask, byte dev, byte[] reg, byte[] data) { return Xfer(true, gpu, mask, dev, reg, data); }
    public static int Read(IntPtr gpu, uint mask, byte dev, byte[] reg, byte[] data) { return Xfer(false, gpu, mask, dev, reg, data); }
}

public class Output
{
    public IntPtr Gpu; public uint Mask; public string Product; public bool Connected;
    public override string ToString() { return string.Format("output 0x{0:X8} {1} {2}", Mask, Product ?? "(no EDID)", Connected ? "connected" : "not connected"); }
}

public static class Ddc
{
    // EDID bytes 8-11: manufacturer id + product code, e.g. GSM5CEA
    public static string ReadEdidId(IntPtr gpu, uint mask)
    {
        // Prefer the driver's cached EDID. Live reads over DisplayPort often ignore the offset and come back
        // shifted, so the fallback reads a whole block, checks its checksum and rotates it to the header.
        byte[] d = null;
        byte[] cached = Nv.CachedEdid(gpu, mask);
        if (cached != null && cached[0] == 0 && cached[1] == 0xFF && cached[7] == 0) { d = new byte[16]; Array.Copy(cached, d, 16); }
        for (int attempt = 0; attempt < 6 && d == null; attempt++)
        {
            // Monitors differ: some need one 128-byte read, others 16-byte pieces each with its own offset.
            byte[] raw = new byte[128]; bool readOk = true;
            if (attempt % 2 == 0) readOk = Nv.Read(gpu, mask, 0xA0, new byte[] { 0 }, raw) == 0;
            else for (int off = 0; off < 128 && readOk; off += 16)
            {
                byte[] part = new byte[16];
                readOk = Nv.Read(gpu, mask, 0xA0, new byte[] { (byte)off }, part) == 0;
                Array.Copy(part, 0, raw, off, 16);
            }
            if (!readOk) continue;
            int sum = 0; foreach (byte x in raw) sum += x;
            if ((sum & 0xFF) != 0) continue;  // torn read (e.g. while the monitor changes input)
            for (int s = 0; s < 128; s++)
            {
                bool ok = true;
                for (int k = 0; k < 8 && ok; k++) ok = raw[(s + k) % 128] == (k == 0 || k == 7 ? 0x00 : 0xFF);
                if (ok) { d = new byte[16]; for (int k = 0; k < 16; k++) d[k] = raw[(s + k) % 128]; break; }
            }
        }
        if (d == null) return null;
        int m = (d[8] << 8) | d[9];
        string mfg = new string(new char[] { (char)('@' + ((m >> 10) & 31)), (char)('@' + ((m >> 5) & 31)), (char)('@' + (m & 31)) });
        return mfg + ((d[11] << 8) | d[10]).ToString("X4");
    }

    public static List<Output> Outputs()
    {
        Nv.Init();
        List<Output> list = new List<Output>();
        foreach (IntPtr g in Nv.Gpus)
        {
            uint all = Nv.AllOutputs(g), conn = Nv.ConnectedOutputs(g);
            for (int b = 0; b < 32; b++)
            {
                uint m = 1u << b; if ((all & m) == 0) continue;
                Output o = new Output(); o.Gpu = g; o.Mask = m; o.Connected = (conn & m) != 0;
                o.Product = ReadEdidId(g, m);
                list.Add(o);
            }
        }
        return list;
    }

    // DDC/CI Set VCP. src = host source address: 0x51 standard, 0x50 LG alternate.
    public static int SetVcp(Output o, byte src, byte vcp, ushort value)
    {
        byte[] p = { 0x84, 0x03, vcp, (byte)(value >> 8), (byte)value, 0 };
        byte chk = (byte)(0x6E ^ src);
        for (int i = 0; i < 5; i++) chk ^= p[i];
        p[5] = chk;
        return Nv.Write(o.Gpu, o.Mask, 0x6E, new byte[] { src }, p);
    }

    // DDC/CI Get VCP (standard source address). Returns current value or -1.
    public static int GetVcp(Output o, byte vcp)
    {
        for (int attempt = 0; attempt < 3; attempt++)
        {
            byte[] p = { 0x82, 0x01, vcp, 0 };
            p[3] = (byte)(0x6E ^ 0x51 ^ p[0] ^ p[1] ^ p[2]);
            if (Nv.Write(o.Gpu, o.Mask, 0x6E, new byte[] { 0x51 }, p) != 0) { Thread.Sleep(50); continue; }
            Thread.Sleep(50);
            byte[] r = new byte[11];
            if (Nv.Read(o.Gpu, o.Mask, 0x6F, null, r) != 0) { Thread.Sleep(50); continue; }
            // r: 6E 88 02 rc vcp type mh ml sh sl chk
            if (r[1] == 0x88 && r[2] == 0x02 && r[3] == 0x00 && r[4] == vcp) return (r[8] << 8) | r[9];
            Thread.Sleep(50);
        }
        return -1;
    }
}
