// Widgets with virtual methods, for the C++ page's handles and its Volt subclass.
#pragma once
#include <string>
#include <utility>

namespace gui {
class Widget {
public:
    explicit Widget(std::string name) : text(std::move(name)) {}
    virtual ~Widget() = default;
    virtual int width() const = 0;
    virtual void click(int times) { clicks += times; }
    const std::string &name() const { return text; }
    int clicks = 0;

protected:
    void bump(int by) { clicks += by; }

private:
    std::string text;
};

class Label : public Widget {
public:
    explicit Label(std::string text) : Widget(std::move(text)) {}
    int width() const override { return static_cast<int>(name().size()); }
};

inline int show(Widget &w) {
    w.click(2);
    return w.width();
}
inline Widget *widest(Widget *a, Widget *b) { return a->width() < b->width() ? b : a; }
}
