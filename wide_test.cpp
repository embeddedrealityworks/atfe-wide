#include <iostream>
#include <sstream>
#include <string>
#include <string_view>

int main() {
  std::wostringstream out;
  out << L"wide " << 42 << L' ' << 1.5;
  std::wstring const text = out.str();
  std::wstring_view const view{text};
  if (view != L"wide 42 1.5" || std::stoi(std::to_wstring(-7)) != -7 ||
      std::hash<std::wstring_view>{}(view) != std::hash<std::wstring>{}(text)) {
    return 1;
  }
  std::wcout << view << std::endl;
  return std::wcout ? 0 : 2;
}
