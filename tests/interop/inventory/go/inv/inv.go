// Package inv is what tests/interop/inventory/go/main.volt imports: a small package of the everyday
// kind, with the names Volt can't take as they are (keywords, non-ASCII ones, two types called Point).
package inv

import (
	"errors"
	"fmt"
	"math"
	"strings"

	"example.com/inv/geo"
	"example.com/money"
)

// Place is where an item is kept.
type Place uint8

const (
	Shelf Place = 1
	// Back is at the back.
	Back Place = 4
)

type Point struct{ X, Y int32 }

type Item struct {
	ID    uint32
	Name  string
	Price float64
	Place Place
	Tags  []string
}

const MaxItems = 2
const Motto = "hé \"q\" {}"

// Inventory holds items.
type Inventory struct {
	Title string
	items []*Item
}

func New(title string) *Inventory { return &Inventory{Title: title} }

func (v *Inventory) Add(name string, price float64, place Place, tags ...string) (uint32, error) {
	if name == "" {
		return 0, errors.New("bad name")
	}
	if len(v.items) >= MaxItems {
		return 0, fmt.Errorf("full at %d", MaxItems)
	}
	id := uint32(len(v.items))
	v.items = append(v.items, &Item{ID: id, Name: name, Price: price, Place: place, Tags: tags})
	return id, nil
}

// Find gives nil when there's no such item.
func (v *Inventory) Find(name string) *Item {
	for _, i := range v.items {
		if i.Name == name {
			return i
		}
	}
	return nil
}

func (v *Inventory) MapPrices(f func(float64) float64) {
	for _, i := range v.items {
		i.Price = f(i.Price)
	}
}

func (v *Inventory) Delete(id uint32) bool { return id < uint32(len(v.items)) }

func Quote(s string) string         { return "«" + s + "»" }
func Match(this, val int) string    { return fmt.Sprint(this, val) }
func Größe(länge int) int           { return länge * 2 }
func SwapPoint(p Point) Point       { return Point{p.Y, p.X} }
func GeoLen(p geo.Point) float64    { return math.Hypot(p.X, p.Y) }
func Doubled(p geo.Point) geo.Point { p.Scale(2); return p }
func Split(s string) []string       { return strings.Split(s, ",") }
func Cents(x float64) int64         { return money.Cents(x) }

// Logger is implemented by Volt.
type Logger interface {
	Log(line string)
	Level() int
}

func RunWith(l Logger, n int) int {
	for i := 0; i < n; i++ {
		l.Log(fmt.Sprintf("line %d", i))
	}
	return l.Level()
}
