package shop;

import java.util.ArrayList;
import java.util.List;

/**
 * What tests/interop/inventory/java/main.volt imports: a small library of the everyday kind, with the
 * names Volt can't take as they are (keywords, non-ASCII ones, two classes called Point) and text Java
 * keeps in two chars, or encodes its own way (a NUL).
 */
public class Inventory {
    public static final int MAX_ITEMS = 2;
    public static final String MOTTO = "hé \"q\" {} 😀";

    public static class BadName extends Exception {
        public BadName(String m) {
            super(m);
        }
    }

    private final List<Item> items = new ArrayList<>();
    public final String title;

    public Inventory(String title) {
        this.title = title;
    }

    public int add(String name, double price, Place place, String... tags) throws BadName {
        if (name.isEmpty()) {
            throw new BadName("schlechter Name: ß");
        }
        items.add(new Item(items.size(), name, price, place, List.of(tags), 7));
        return items.size() - 1;
    }

    public Item get(String name) {
        return items.stream().filter(i -> i.name().equals(name)).findFirst().orElse(null);
    }

    public List<Item> all() {
        return items;
    }

    public boolean delete(int id) {
        return id < items.size();
    }

    public static String quote(String s) {
        return "«" + s + "»";
    }

    public static int length(String s) {
        return s.length();
    }

    public static String match(int fn, int val) {
        return fn + ":" + val;
    }

    public static int größe(int länge) {
        return länge * 2;
    }

    public static Point swap(Point p) {
        return new Point(p.y, p.x);
    }

    public static double len(shop.geo.Point p) {
        return Math.hypot(p.x, p.y);
    }

    public static String nul() {
        return "a\0😀";
    }
}
