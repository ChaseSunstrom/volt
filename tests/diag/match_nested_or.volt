// alternatives inside a pattern: the arm to write instead
enum shape { CIRCLE: i32, RECT: (i32, i32), POINT }

fn small(s: shape) -> bool {
    return match (s) {
        .CIRCLE(1 | 2) => true,
        default => false,
    };
}

fn deep(p: (shape, i32)) -> bool {
    return match (p) {
        (.POINT, _) | (.RECT(1, 2 | 3..=5), 0) if p.1 == 0 => true,
        default => false,
    };
}

fn main() -> void {}
