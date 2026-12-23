using System.Drawing;
using System.Drawing.Imaging;
using System.Text;

namespace OpenPointerCompanion.Pairing;

/// <summary>Byte-mode QR image, error correction M, versions 1 through 15.</summary>
internal static class QrCode
{
    private static readonly (int Data, int Ecc, int G1, int D1, int G2, int D2)[] EccM =
    [
        default,
        (16, 10, 1, 16, 0, 0),
        (28, 16, 1, 28, 0, 0),
        (44, 26, 1, 44, 0, 0),
        (64, 18, 2, 32, 0, 0),
        (86, 24, 2, 43, 0, 0),
        (108, 16, 4, 27, 0, 0),
        (124, 18, 4, 31, 0, 0),
        (154, 22, 2, 38, 2, 39),
        (182, 22, 3, 36, 2, 37),
        (216, 26, 4, 43, 1, 44),
        (254, 30, 1, 50, 4, 51),
        (290, 22, 6, 36, 2, 37),
        (334, 22, 8, 37, 1, 38),
        (365, 24, 4, 40, 5, 41),
        (415, 24, 5, 41, 5, 42),
    ];

    private static readonly int[][] Align =
    [
        [],
        [],
        [6, 18],
        [6, 22],
        [6, 26],
        [6, 30],
        [6, 34],
        [6, 22, 38],
        [6, 24, 42],
        [6, 26, 46],
        [6, 28, 50],
        [6, 30, 54],
        [6, 32, 58],
        [6, 34, 62],
        [6, 26, 46, 66],
        [6, 26, 48, 70],
    ];

    private static readonly int[] GfExp = new int[512];
    private static readonly int[] GfLog = new int[256];

    static QrCode()
    {
        var x = 1;
        for (var i = 0; i < 255; i++)
        {
            GfExp[i] = x;
            GfLog[x] = i;
            x <<= 1;
            if ((x & 0x100) != 0)
            {
                x ^= 0x11D;
            }
        }

        for (var i = 255; i < 512; i++)
        {
            GfExp[i] = GfExp[i - 255];
        }
    }

    public static Bitmap? Render(string text, int scale = 8, int quiet = 4)
    {
        var modules = Encode(text);
        if (modules == null)
        {
            return null;
        }

        var n = modules.GetLength(0);
        var dim = (n + quiet * 2) * scale;
        var bitmap = new Bitmap(dim, dim, PixelFormat.Format32bppArgb);
        for (var y = 0; y < dim; y++)
        {
            var my = y / scale - quiet;
            for (var x = 0; x < dim; x++)
            {
                var mx = x / scale - quiet;
                var dark = my >= 0 && mx >= 0 && my < n && mx < n && modules[my, mx] == 1;
                bitmap.SetPixel(x, y, dark ? Color.Black : Color.White);
            }
        }

        return bitmap;
    }

    private static int[,]? Encode(string text)
    {
        var payload = Encoding.UTF8.GetBytes(text);
        var version = ChooseVersion(payload.Length);
        if (version == 0)
        {
            return null;
        }

        var data = EncodeData(payload, version);
        var codewords = Interleave(data, version);
        var n = 21 + 4 * (version - 1);
        var modules = new int[n, n];
        var reserved = new bool[n, n];
        for (var r = 0; r < n; r++)
        {
            for (var c = 0; c < n; c++)
            {
                modules[r, c] = -1;
            }
        }

        DrawFinder(modules, reserved, 0, 0);
        DrawFinder(modules, reserved, 0, n - 7);
        DrawFinder(modules, reserved, n - 7, 0);
        DrawAlignment(modules, reserved, version);
        DrawTiming(modules, reserved);
        ReserveFormat(reserved, n);
        modules[n - 8, 8] = 1;
        reserved[n - 8, 8] = true;
        DrawVersion(modules, reserved, version);
        PlaceData(modules, reserved, codewords, version);

        int[,]? best = null;
        var bestScore = int.MaxValue;
        for (var mask = 0; mask < 8; mask++)
        {
            var candidate = (int[,])modules.Clone();
            for (var r = 0; r < n; r++)
            {
                for (var c = 0; c < n; c++)
                {
                    if (!reserved[r, c] && Mask(mask, r, c))
                    {
                        candidate[r, c] ^= 1;
                    }
                }
            }

            DrawFormat(candidate, mask);
            var score = Penalty(candidate);
            if (score < bestScore)
            {
                bestScore = score;
                best = candidate;
            }
        }

        return best;
    }

    private static int ChooseVersion(int nbytes)
    {
        for (var version = 1; version <= 15; version++)
        {
            var countBits = version < 10 ? 8 : 16;
            var needed = 4 + countBits + 8 * nbytes;
            if (needed <= EccM[version].Data * 8)
            {
                return version;
            }
        }

        return 0;
    }

    private static byte[] EncodeData(byte[] payload, int version)
    {
        var dataCw = EccM[version].Data;
        var bits = new List<int>();
        Put(bits, 0b0100, 4);
        Put(bits, payload.Length, version < 10 ? 8 : 16);
        foreach (var value in payload)
        {
            Put(bits, value, 8);
        }

        var capacity = dataCw * 8;
        Put(bits, 0, Math.Min(4, capacity - bits.Count));
        while (bits.Count % 8 != 0)
        {
            bits.Add(0);
        }

        var pad = new[] { 0xEC, 0x11 };
        var padIndex = 0;
        while (bits.Count < capacity)
        {
            Put(bits, pad[padIndex % 2], 8);
            padIndex++;
        }

        var output = new byte[dataCw];
        for (var i = 0; i < dataCw; i++)
        {
            var value = 0;
            for (var b = 0; b < 8; b++)
            {
                value = (value << 1) | bits[i * 8 + b];
            }

            output[i] = (byte)value;
        }

        return output;
    }

    private static void Put(List<int> bits, int value, int width)
    {
        for (var i = width - 1; i >= 0; i--)
        {
            bits.Add((value >> i) & 1);
        }
    }

    private static byte[] Interleave(byte[] data, int version)
    {
        var spec = EccM[version];
        var blocks = new List<byte[]>();
        var eccs = new List<byte[]>();
        var offset = 0;
        for (var i = 0; i < spec.G1; i++)
        {
            var block = data[offset..(offset + spec.D1)];
            offset += spec.D1;
            blocks.Add(block);
            eccs.Add(RsEncode(block, spec.Ecc));
        }

        for (var i = 0; i < spec.G2; i++)
        {
            var block = data[offset..(offset + spec.D2)];
            offset += spec.D2;
            blocks.Add(block);
            eccs.Add(RsEncode(block, spec.Ecc));
        }

        var output = new List<byte>();
        var maxData = blocks.Max(block => block.Length);
        for (var i = 0; i < maxData; i++)
        {
            foreach (var block in blocks)
            {
                if (i < block.Length)
                {
                    output.Add(block[i]);
                }
            }
        }

        for (var i = 0; i < spec.Ecc; i++)
        {
            foreach (var ecc in eccs)
            {
                output.Add(ecc[i]);
            }
        }

        return output.ToArray();
    }

    private static byte[] RsEncode(byte[] data, int eccLen)
    {
        var gen = RsGenerator(eccLen);
        var ecc = new byte[eccLen];
        foreach (var value in data)
        {
            var factor = value ^ ecc[0];
            Array.Copy(ecc, 1, ecc, 0, eccLen - 1);
            ecc[eccLen - 1] = 0;
            if (factor == 0)
            {
                continue;
            }

            for (var i = 0; i < eccLen; i++)
            {
                ecc[i] ^= (byte)GfMul(gen[i + 1], factor);
            }
        }

        return ecc;
    }

    private static int[] RsGenerator(int degree)
    {
        var poly = new List<int> { 1 };
        for (var i = 0; i < degree; i++)
        {
            var next = new int[poly.Count + 1];
            for (var j = 0; j < poly.Count; j++)
            {
                next[j] ^= poly[j];
                next[j + 1] ^= GfMul(poly[j], GfExp[i]);
            }

            poly = [.. next];
        }

        return poly.ToArray();
    }

    private static int GfMul(int a, int b)
    {
        if (a == 0 || b == 0)
        {
            return 0;
        }

        return GfExp[GfLog[a] + GfLog[b]];
    }

    private static void SetFn(int[,] modules, bool[,] reserved, int r, int c, bool dark)
    {
        modules[r, c] = dark ? 1 : 0;
        reserved[r, c] = true;
    }

    private static void DrawFinder(int[,] modules, bool[,] reserved, int r0, int c0)
    {
        var n = modules.GetLength(0);
        for (var r = -1; r <= 7; r++)
        {
            for (var c = -1; c <= 7; c++)
            {
                var rr = r0 + r;
                var cc = c0 + c;
                if (rr < 0 || cc < 0 || rr >= n || cc >= n)
                {
                    continue;
                }

                var dark = r is 0 or 6 || c is 0 or 6 || (r is >= 2 and <= 4 && c is >= 2 and <= 4);
                if (r is -1 or 7 || c is -1 or 7)
                {
                    dark = false;
                }

                SetFn(modules, reserved, rr, cc, dark);
            }
        }
    }

    private static void DrawAlignment(int[,] modules, bool[,] reserved, int version)
    {
        foreach (var r in Align[version])
        {
            foreach (var c in Align[version])
            {
                if (reserved[r, c])
                {
                    continue;
                }

                for (var dr = -2; dr <= 2; dr++)
                {
                    for (var dc = -2; dc <= 2; dc++)
                    {
                        SetFn(modules, reserved, r + dr, c + dc, Math.Max(Math.Abs(dr), Math.Abs(dc)) != 1);
                    }
                }
            }
        }
    }

    private static void DrawTiming(int[,] modules, bool[,] reserved)
    {
        var n = modules.GetLength(0);
        for (var i = 0; i < n; i++)
        {
            if (!reserved[6, i])
            {
                SetFn(modules, reserved, 6, i, i % 2 == 0);
            }

            if (!reserved[i, 6])
            {
                SetFn(modules, reserved, i, 6, i % 2 == 0);
            }
        }
    }

    private static void ReserveFormat(bool[,] reserved, int n)
    {
        for (var i = 0; i < 9; i++)
        {
            if (i == 6)
            {
                continue;
            }

            reserved[8, i] = true;
            reserved[i, 8] = true;
        }

        for (var i = 0; i < 8; i++)
        {
            reserved[8, n - 1 - i] = true;
            reserved[n - 1 - i, 8] = true;
        }
    }

    private static void DrawVersion(int[,] modules, bool[,] reserved, int version)
    {
        if (version < 7)
        {
            return;
        }

        var bits = VersionBits(version);
        var n = modules.GetLength(0);
        for (var i = 0; i < 18; i++)
        {
            var dark = ((bits >> i) & 1) == 1;
            var r = i / 3;
            var c = i % 3;
            SetFn(modules, reserved, r, n - 11 + c, dark);
            SetFn(modules, reserved, n - 11 + c, r, dark);
        }
    }

    private static int VersionBits(int version)
    {
        var value = version << 12;
        const int gen = 0x1F25;
        for (var i = 5; i >= 0; i--)
        {
            if ((value & (1 << (i + 12))) != 0)
            {
                value ^= gen << i;
            }
        }

        return (version << 12) | value;
    }

    private static int FormatBits(int mask)
    {
        var data = mask; // ECC M is 00
        var value = data << 10;
        const int gen = 0x537;
        for (var i = 4; i >= 0; i--)
        {
            if ((value & (1 << (i + 10))) != 0)
            {
                value ^= gen << i;
            }
        }

        return ((data << 10) | value) ^ 0x5412;
    }

    private static void DrawFormat(int[,] modules, int mask)
    {
        var bits = FormatBits(mask);
        var n = modules.GetLength(0);
        (int R, int C)[] first =
        [
            (8, 0), (8, 1), (8, 2), (8, 3), (8, 4), (8, 5), (8, 7), (8, 8),
            (7, 8), (5, 8), (4, 8), (3, 8), (2, 8), (1, 8), (0, 8),
        ];
        (int R, int C)[] second =
        [
            (n - 1, 8), (n - 2, 8), (n - 3, 8), (n - 4, 8), (n - 5, 8), (n - 6, 8), (n - 7, 8),
            (8, n - 8), (8, n - 7), (8, n - 6), (8, n - 5), (8, n - 4), (8, n - 3), (8, n - 2), (8, n - 1),
        ];
        for (var i = 0; i < 15; i++)
        {
            var dark = ((bits >> (14 - i)) & 1) == 1;
            modules[first[i].R, first[i].C] = dark ? 1 : 0;
            modules[second[i].R, second[i].C] = dark ? 1 : 0;
        }
    }

    private static bool Mask(int mask, int r, int c) => mask switch
    {
        0 => (r + c) % 2 == 0,
        1 => r % 2 == 0,
        2 => c % 3 == 0,
        3 => (r + c) % 3 == 0,
        4 => (r / 2 + c / 3) % 2 == 0,
        5 => (r * c) % 2 + (r * c) % 3 == 0,
        6 => ((r * c) % 2 + (r * c) % 3) % 2 == 0,
        _ => ((r + c) % 2 + (r * c) % 3) % 2 == 0,
    };

    private static void PlaceData(int[,] modules, bool[,] reserved, byte[] codewords, int version)
    {
        var n = modules.GetLength(0);
        var bits = new List<int>();
        foreach (var value in codewords)
        {
            for (var i = 7; i >= 0; i--)
            {
                bits.Add((value >> i) & 1);
            }
        }

        var remainder = version == 1 ? 0 : version < 7 ? 7 : version < 14 ? 0 : 3;
        bits.AddRange(Enumerable.Repeat(0, remainder));
        var index = 0;
        var upward = true;
        for (var c = n - 1; c > 0; c -= 2)
        {
            if (c == 6)
            {
                c--;
            }

            for (var i = 0; i < n; i++)
            {
                var r = upward ? n - 1 - i : i;
                for (var dc = 0; dc >= -1; dc--)
                {
                    var cc = c + dc;
                    if (reserved[r, cc])
                    {
                        continue;
                    }

                    modules[r, cc] = index < bits.Count ? bits[index] : 0;
                    index++;
                }
            }

            upward = !upward;
        }
    }

    private static int Penalty(int[,] modules)
    {
        var n = modules.GetLength(0);
        var score = 0;
        for (var r = 0; r < n; r++)
        {
            var run = 1;
            for (var c = 1; c < n; c++)
            {
                if (modules[r, c] == modules[r, c - 1])
                {
                    run++;
                }
                else
                {
                    if (run >= 5)
                    {
                        score += run - 2;
                    }

                    run = 1;
                }
            }

            if (run >= 5)
            {
                score += run - 2;
            }
        }

        for (var c = 0; c < n; c++)
        {
            var run = 1;
            for (var r = 1; r < n; r++)
            {
                if (modules[r, c] == modules[r - 1, c])
                {
                    run++;
                }
                else
                {
                    if (run >= 5)
                    {
                        score += run - 2;
                    }

                    run = 1;
                }
            }

            if (run >= 5)
            {
                score += run - 2;
            }
        }

        for (var r = 0; r < n - 1; r++)
        {
            for (var c = 0; c < n - 1; c++)
            {
                if (modules[r, c] == modules[r, c + 1] && modules[r, c] == modules[r + 1, c] && modules[r, c] == modules[r + 1, c + 1])
                {
                    score += 3;
                }
            }
        }

        int[] pattern = [1, 0, 1, 1, 1, 0, 1, 0, 0, 0, 0];
        int[] pattern2 = [0, 0, 0, 0, 1, 0, 1, 1, 1, 0, 1];
        for (var r = 0; r < n; r++)
        {
            for (var c = 0; c <= n - 11; c++)
            {
                if (Match(modules, r, c, pattern, true) || Match(modules, r, c, pattern2, true))
                {
                    score += 40;
                }
            }
        }

        for (var c = 0; c < n; c++)
        {
            for (var r = 0; r <= n - 11; r++)
            {
                if (Match(modules, r, c, pattern, false) || Match(modules, r, c, pattern2, false))
                {
                    score += 40;
                }
            }
        }

        var dark = 0;
        foreach (var cell in modules)
        {
            dark += cell;
        }

        var percent = dark * 100 / (n * n);
        score += Math.Abs(percent - 50) / 5 * 10;
        return score;
    }

    private static bool Match(int[,] modules, int r, int c, int[] pattern, bool row)
    {
        for (var i = 0; i < pattern.Length; i++)
        {
            var value = row ? modules[r, c + i] : modules[r + i, c];
            if (value != pattern[i])
            {
                return false;
            }
        }

        return true;
    }
}
