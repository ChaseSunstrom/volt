// What tests/interop/inventory/dotnet/main.volt imports: a small library of the everyday kind, with
// the names Volt (or C#) can't take as they are (keywords, non-ASCII ones, two types called Point).
using System;
using System.Collections.Generic;
using System.Linq;

namespace Shop.Geo
{
    public struct Point
    {
        public double X, Y;
        public double Norm() => Math.Sqrt(X * X + Y * Y);
    }
}

namespace Shop
{
    public enum Place : byte { Shelf = 1, Back = 4 }

    public struct Point { public int X, Y; }

    /// <summary>An item.</summary>
    public record Item(int Id, string Name, double Price, Place Place)
    {
        public int @fn = 7;
        public int @class { get; set; } = 8;
    }

    public class Inventory
    {
        public const int MaxItems = 2;
        public const string Motto = "hé \"q\" {} 😀";
        private readonly List<Item> items = new();
        public string Title { get; init; }
        public string Label { get; set; } = "none";

        public Inventory(string title) { Title = title; }

        public int Add(string name, double price, Place place)
        {
            items.Add(new Item(items.Count, name, price, place));
            return items.Count - 1;
        }

        public Item? Find(string name) => items.FirstOrDefault(i => i.Name == name);

        public void MapPrices(Func<double, double> f)
        {
            for (int i = 0; i < items.Count; i++)
            {
                items[i] = items[i] with { Price = f(items[i].Price) };
            }
        }

        public bool Delete(int id) => id < items.Count;
        public static string Quote(string s) => $"«{s}»";
        public static string Match(int fn, int val, string @class) => $"{fn}{val}{@class}";
        public static int Größe(int länge) => länge * 2;
        public static Point Swap(Point p) => new Point { X = p.Y, Y = p.X };
        public static double Len(Geo.Point p) => p.Norm();
        public static string Nul() => "a\0b";
    }
}
