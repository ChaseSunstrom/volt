// What tests/interop/inventory/kotlin/main.volt imports: a small library of the everyday kind, with the
// names Volt can't take as they are (keywords, Kotlin's own in backticks, non-ASCII ones).
package shop

/** Where an item is kept. */
enum class Place(val label: String) { SHELF("shelf"), BACK("at the back") }

data class Point(val x: Int, val y: Int)

class BadName(message: String) : Exception(message)

const val MAX_ITEMS = 2
val MOTTO = "hé \"q\" {} \$x"

/** Holds items. */
class Inventory(val title: String) {
    private val prices = mutableListOf<Double>()
    private val names = mutableListOf<String>()

    fun add(name: String, price: Double, place: Place = Place.SHELF, vararg tags: String): Int {
        if (name.isEmpty()) throw BadName("bad name")
        names += "$name (${place.label}, ${tags.size})"; prices += price
        return names.size - 1
    }

    fun name(id: Int): String? = names.getOrNull(id)
    val total: Double get() = prices.sum()
    fun delete(id: Int): Boolean = id < names.size

    companion object {
        fun named(title: String): Inventory = Inventory(title)
    }
}

fun quote(s: String): String = "«$s»"
fun größe(länge: Int): Int = länge * 2
fun `match`(fn: Int, `val`: Int): String = "$fn:$`val`"
fun swapPoint(p: Point): Point = Point(p.y, p.x)
fun split(s: String): List<String> = s.split(",")
fun nul(): String = "a\u0000😀"
fun one(): Int = 1; fun two(): Int = 2
