// Package geo has points.
package geo

// Point is like the inv package's Point, by the same name.
type Point struct{ X, Y float64 }

func (p *Point) Scale(k float64) { p.X *= k; p.Y *= k }
