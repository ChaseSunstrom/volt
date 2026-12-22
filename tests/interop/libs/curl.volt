// libcurl, as installed (curl/curl.h; link with -lcurl): curl_easy_setopt, which its header makes a
// type-checking macro in C, a URL taken apart, and an error's text
use std::io;
use { "curl/curl.h" } as curl;

fn main() -> void {
    val info = curl::curl_version_info(curl::CURLVERSION_NOW);
    std::println("{}", @cast<i32>(info->version_num) == curl::LIBCURL_VERSION_NUM);
    val h = curl::curl_easy_init();
    std::println("{}", curl::curl_easy_setopt(h, curl::CURLOPT_URL, "nowhere://x") == curl::CURLE_OK);
    std::println("{}", curl::curl_easy_setopt(h, curl::CURLOPT_TIMEOUT_MS, 1000) == curl::CURLE_OK);
    val r = curl::curl_easy_perform(h);
    std::println("{} {}", r == curl::CURLE_UNSUPPORTED_PROTOCOL, curl::curl_easy_strerror(r));
    curl::curl_easy_cleanup(h);
    val u = curl::curl_url();
    curl::curl_url_set(u, curl::CURLUPART_URL, "https://example.com:81/a?b=c", 0);
    var part: cstr? = null;
    curl::curl_url_get(u, curl::CURLUPART_HOST, &part, 0);
    std::println("{}", part ?? "?");
    curl::curl_free(@cast<void*>(part));
    curl::curl_url_cleanup(u);
}
