// Package odd is what tests/interop/odd/go/main.volt imports: members Volt can't take, or can only
// take part of, which don't keep the others out.
package odd

import (
	"context"
	"math"
	"unsafe"
)

const Huge = 1 << 100
const Max uint64 = math.MaxUint64

type Level uint64

const (
	Low  Level = 0
	High Level = math.MaxUint64
)

// A method takes any number of arguments, and one a named func: Go's values of it alone.
type Tool interface {
	Count(xs ...int) int
	Use(s Step) int
}
type Step func(int) int

type hammer struct{ hits int }

func (h *hammer) Count(xs ...int) int { h.hits += len(xs); return h.hits }
func (h *hammer) Use(s Step) int      { return s(h.hits) }
func NewTool() Tool                   { return &hammer{1} }

// Volt's types can have it.
type Named interface{ Name() string }

func Greet(n Named) string { return "hi " + n.Name() }

// Context has a method giving a one-way channel.
func Expired(ctx context.Context) bool { return ctx.Err() != nil }

// A func that gives itself, and one that takes and gives funcs.
type State func(int) State

func Run(s State) int { return 0 }
func Make(f func(func(int) int) func() int) int {
	return f(func(x int) int { return x + 1 })()
}

func Raw(p unsafe.Pointer) uintptr { return uintptr(p) }

type hidden struct{ X int }

func Hidden() hidden { return hidden{3} }

// Results that are handles of Go's: their methods panic as Go does.
func Chan() chan int              { return make(chan int, 1) }
func Grid() [][]int               { return [][]int{{1, 2}, {3}} }
func NilMap() map[string]int      { return nil }
func Nowhere() *map[string]int    { return nil }
func Clear(m map[string]int) bool { return len(m) == 0 }

type Node struct {
	Next *Node
	Val  int
	kept bool
}

func (n *Node) After() int { return n.Next.Val }
func NewNode() *Node       { return &Node{Val: 4} }

// Two names for one value, and names that are one in Volt.
type Color int

const (
	Red     Color = 1
	Crimson Color = 1
	Green   Color = 5
)

func Paint(c Color) Color             { return c + 4 }
func Minus(match int, match_ int) int { return match - match_ }
