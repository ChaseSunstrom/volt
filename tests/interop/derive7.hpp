// virtual methods with the names of what a derived class is made from (cpp_derive7.volt)
#pragma once
#include <string>

namespace d7 {
class part {
  public:
    virtual ~part() = default;
    virtual std::string name() const { return "part"; }
    virtual int drop(int x) { return x; }
    virtual int copies() const = 0;
};
inline std::string told(part &p) { return p.name() + " " + std::to_string(p.drop(3)) + " " + std::to_string(p.copies()); }
}
