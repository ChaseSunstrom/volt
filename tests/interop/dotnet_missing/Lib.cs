// A library with members, and one type, that need an assembly that isn't there (Parts.cs).
namespace lib;

public class Cart {
    public int Load = 4;
    public int Weigh(int more) => Load + more;
    public parts.Wheel Wheel() => new parts.Wheel();
    public int Fit(parts.Wheel w) => w.Size;
    public parts.Wheel Spare { get; set; }
}

public class Mill : parts.Machine {
    public int Grind() => Year;
}

public static class Tools {
    public static int Twice(int x) => x * 2;
    public static parts.Wheel Make() => new parts.Wheel();
}
