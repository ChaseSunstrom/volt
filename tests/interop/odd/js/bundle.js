// as a bundler writes a module: declarations first, and a list of what's exported
import { gone } from "./nowhere";
var a = (x) => x * 2;
var Counter = class {
  n = 0;
  add(x) { this.n += x; return this.n; }
};
export {
  a as twice,
  Counter,
  gone as unused
};
