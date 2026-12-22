package shop;

import java.util.List;

/** An item. */
public record Item(int id, String name, double price, Place place, List<String> tags, int match) {}
