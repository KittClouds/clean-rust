#include "llama.h"

#include <cstdlib>
#include <iostream>
#include <string_view>

int main() {
    const char* mode = std::getenv("LLAMA_E012_RENDER_ONLY");
    if (!mode || std::string_view(mode) != "1") {
        return 2;
    }

    const llama_batch empty{};
    if (llama_encode(nullptr, empty) != -3 || llama_decode(nullptr, empty) != -3) {
        return 3;
    }

    std::cout << "E012_RENDER_ONLY_ENCODE_AND_DECODE_REFUSED\n";
    return 0;
}
