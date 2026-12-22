package shop;

/** Where an item is kept: one constant with a body, which javac makes a class of its own. */
public enum Place {
    SHELF,
    BACK {
        @Override
        public String label() {
            return "at the back";
        }
    };

    public String label() {
        return name().toLowerCase();
    }
}
