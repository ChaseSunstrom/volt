// An assembly with members Volt can't take, or takes only part of: each once kept the whole
// assembly out. See main.volt.
namespace Odd;

// past long.MaxValue
public enum Wide : ulong { Small = 1, Mid = 1UL << 63, Top = ulong.MaxValue }

// two names for one value, two names that are one in Volt, and none at all
[Flags]
public enum Perm { None = 0, Read = 1, Write = 2, Both = Read | Write, Default = None }
public enum Words { match, match_, Other }
public enum Nothing { }

public static class Calls
{
    public static Wide Same(Wide w) => w;
    public static ulong Number(Wide w) => (ulong)w;
    public static Perm Allow(Perm p) => p | Perm.Write;
    public static int Word(Words w) => (int)w;
    public static Nothing Never(Nothing n) => n;
    public static Dictionary<Wide, int> Counts() => new();
}

// members of types Volt doesn't have
public unsafe class Members
{
    public delegate*<int, int> Pointer;
    public int* Raw(int* p) => p;
    public Span<int> Part(Span<int> s) => s;
    public ref int Ref(ref int x) => ref x;
    public int this[int i] => i;
    public static Members operator +(Members a, Members b) => a;
    [Obsolete("gone", true)] public int Gone() => 1;
    public int WriteOnly { set { } }
    public int Good() => 5;
}

public ref struct OnStack
{
    public Span<int> Values;
}

public class Needs
{
    public required int X { get; set; }
}

[Obsolete("gone", true)]
public class GoneType
{
    public int A() => 1;
}

// names that are one in Volt, or Volt's own
public class match
{
    public int type = 6;
    public int error() => 1;
    public int copy(int match, int match_) => match - match_;
}

public class match_ { }

public class str
{
    public int is_null() => 8;
}
