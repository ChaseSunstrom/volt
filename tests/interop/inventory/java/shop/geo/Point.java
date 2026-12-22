package shop.geo;

/** A point like shop.Point, by the same name. */
public final class Point {
    public double x, y;

    public Point(double x, double y) {
        this.x = x;
        this.y = y;
    }

    public void scale(double k) {
        x *= k;
        y *= k;
    }
}
