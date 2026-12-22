// A std::map whose keys are text: its pairs come as handles
#pragma once
#include <map>
#include <string>
inline std::map<std::string, int> ages() { return {{"ann", 30}, {"bo", 4}}; }
