// Package money is a module of its own, which inv's go.mod replaces with this directory.
package money

// Cents is x euros in cents.
func Cents(x float64) int64 { return int64(x * 100) }
