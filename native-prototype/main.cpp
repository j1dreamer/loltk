// Native Linux HTTP route scaffold based on strings recovered from the iOS client.
// Account/game semantics are intentionally not fabricated; the proprietary protocol is unknown.
#include <arpa/inet.h>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <iostream>
#include <sstream>
#include <string>
#include <sys/socket.h>
#include <unistd.h>

namespace {
std::string env(const char* key, const char* fallback) {
  const char* v = std::getenv(key);
  return v && *v ? v : fallback;
}

std::string read_file(const std::string& path) {
  std::ifstream in(path, std::ios::binary);
  if (!in) return {};
  std::ostringstream out;
  out << in.rdbuf();
  return out.str();
}

std::string url_decode(const std::string& in) {
  std::string out;
  for (size_t i = 0; i < in.size(); ++i) {
    if (in[i] == '%' && i + 2 < in.size()) {
      char hex[3] = {in[i + 1], in[i + 2], 0};
      char* end = nullptr;
      long n = std::strtol(hex, &end, 16);
      if (end && *end == 0) { out.push_back(static_cast<char>(n)); i += 2; continue; }
    }
    out.push_back(in[i] == '+' ? ' ' : in[i]);
  }
  return out;
}

std::string query_value(const std::string& query, const std::string& name) {
  std::istringstream parts(query);
  std::string item;
  while (std::getline(parts, item, '&')) {
    const auto eq = item.find('=');
    if (eq != std::string::npos && url_decode(item.substr(0, eq)) == name)
      return url_decode(item.substr(eq + 1));
  }
  return {};
}

std::string xml_escape(const std::string& v) {
  std::string o;
  for (char c : v) {
    switch (c) { case '&': o += "&amp;"; break; case '<': o += "&lt;"; break;
      case '>': o += "&gt;"; break; case '"': o += "&quot;"; break;
      case '\'': o += "&apos;"; break; default: o += c; }
  }
  return o;
}

void respond(int fd, int status, const std::string& content_type, const std::string& body,
             bool head_only = false) {
  const char* reason = status == 200 ? "OK" : status == 400 ? "Bad Request" :
                       status == 404 ? "Not Found" : status == 405 ? "Method Not Allowed" :
                       status == 500 ? "Internal Server Error" : "Not Implemented";
  std::ostringstream h;
  h << "HTTP/1.1 " << status << ' ' << reason << "\r\n"
    << "Content-Type: " << content_type << "\r\n"
    << "Content-Length: " << body.size() << "\r\n"
    << "Cache-Control: no-store\r\nConnection: close\r\n\r\n";
  const auto header = h.str();
  (void)send(fd, header.data(), header.size(), MSG_NOSIGNAL);
  if (!head_only) (void)send(fd, body.data(), body.size(), MSG_NOSIGNAL);
}
}

int main() {
  const std::string host = env("GAME_HOST", "");
  if (host.empty() || host.find_first_of("/?# \t\r\n") != std::string::npos) {
    std::cerr << "Set GAME_HOST to a DNS name or IP (no scheme/path).\n";
    return 2;
  }
  const int port = std::atoi(env("HTTP_PORT", "8080").c_str());
  if (port < 1 || port > 65535) { std::cerr << "Invalid HTTP_PORT\n"; return 2; }
  const int game_port = std::atoi(env("GAME_PORT", "8902").c_str());
  const std::string listen_addr = env("LISTEN_ADDR", "127.0.0.1");
  const std::string static_dir = env("STATIC_DIR", "./www");
  const std::string public_base = env("PUBLIC_BASE_URL", ("https://" + host).c_str());
  const std::string default_game_http_base = "http://" + host + ":8089";
  const std::string game_http_base = env("GAME_HTTP_BASE_URL", default_game_http_base.c_str());
  if (public_base.empty() || public_base.find_first_of("\r\n\"<>") != std::string::npos) {
    std::cerr << "Invalid PUBLIC_BASE_URL\n";
    return 2;
  }
  if (game_http_base.rfind("http://", 0) != 0 ||
      game_http_base.find_first_of("\r\n\"<>") != std::string::npos ||
      game_http_base.back() == '/') {
    std::cerr << "GAME_HTTP_BASE_URL must be an http:// origin without a trailing slash\n";
    return 2;
  }

  if (env("PRINT_SERVERLIST", "0") == "1") {
    std::cout << "<?xml version=\"1.0\" encoding=\"utf-8\" ?>\n<root>\n"
              << "  <r id=\"1\" area=\"1区\" name=\"天天英雄\" url=\"" << xml_escape(host)
              << "\" port=\"" << game_port << "\" state=\"1\" channel=\"dev\""
              << " noticeUrl=\"" << xml_escape(game_http_base) << "/patch/notice.txt\""
              << " ucloginproxy=\"" << xml_escape(public_base)
              << "/login_query.php?sid=%s&amp;userId=%s&amp;centerType=%s\""
              << " patchproxy=\"" << xml_escape(game_http_base) << "/patch/patch.xml\"/>\n</root>\n";
    return 0;
  }

  int server = socket(AF_INET, SOCK_STREAM, 0);
  if (server < 0) { perror("socket"); return 1; }
  int reuse = 1; setsockopt(server, SOL_SOCKET, SO_REUSEADDR, &reuse, sizeof(reuse));
  sockaddr_in addr{}; addr.sin_family = AF_INET;
  if (inet_pton(AF_INET, listen_addr.c_str(), &addr.sin_addr) != 1) {
    std::cerr << "LISTEN_ADDR must be an IPv4 address\n"; close(server); return 2;
  }
  addr.sin_port = htons(static_cast<uint16_t>(port));
  if (bind(server, reinterpret_cast<sockaddr*>(&addr), sizeof(addr)) < 0 || listen(server, 32) < 0) {
    perror("bind/listen"); close(server); return 1;
  }
  std::cout << "HTTP discovery scaffold on " << listen_addr << ':' << port << "; game host " << host << ':' << game_port
            << "; no account or game protocol implementation\n";

  for (;;) {
    int client = accept(server, nullptr, nullptr);
    if (client < 0) { perror("accept"); continue; }
    char buffer[8192]{}; const ssize_t n = recv(client, buffer, sizeof(buffer) - 1, 0);
    if (n <= 0) { close(client); continue; }
    std::istringstream req(std::string(buffer, static_cast<size_t>(n)));
    std::string method, target, version; req >> method >> target >> version;
    const bool head_only = method == "HEAD";
    if (method != "GET" && !head_only) {
      respond(client, 405, "text/plain; charset=utf-8", "method not allowed\n");
      close(client);
      continue;
    }
    const auto reply = [client, head_only](int status, const std::string& content_type,
                                           const std::string& body) {
      respond(client, status, content_type, body, head_only);
    };
    const auto qpos = target.find('?');
    const std::string path = target.substr(0, qpos);
    const std::string query = qpos == std::string::npos ? "" : target.substr(qpos + 1);
    if (path == "/healthz") {
      reply(200, "text/plain; charset=utf-8", "ok\n");
    } else if (path == "/serverlist.xml" || path == "/server_list" || path == "/server_apk.xml" ||
               path == "/game_api/server_list" || path == "/patch/serverlist.xml") {
      std::ostringstream xml;
      xml << "<?xml version=\"1.0\" encoding=\"utf-8\" ?>\n<root>\n"
          << "  <r id=\"1\" area=\"1区\" name=\"天天英雄\" url=\"" << xml_escape(host)
          << "\" port=\"" << game_port << "\" state=\"1\" channel=\"dev\""
              << " noticeUrl=\"" << xml_escape(game_http_base) << "/patch/notice.txt\""
              << " ucloginproxy=\"" << xml_escape(public_base)
          << "/login_query.php?sid=%s&amp;userId=%s&amp;centerType=%s\""
              << " patchproxy=\"" << xml_escape(game_http_base) << "/patch/patch.xml\"/>\n</root>\n";
      reply(200, "application/xml; charset=utf-8", xml.str());
    } else if (path == "/patch/notice.txt" || path == "/game/notice.txt") {
      const auto body = read_file(static_dir + "/notice.txt");
      if (body.empty()) reply(500, "text/plain; charset=utf-8", "notice file unavailable\n");
      else reply(200, "text/plain; charset=utf-8", body);
    } else if (path == "/patch/patch.xml") {
      const auto file = query_value(query, "file");
      if (file == "cn.2.4.51.rvp" || file == "cn.2.4.52.rvp") {
        // Serve only the two verified update files needed to reach build 2.4.52.
        const auto body = read_file(static_dir + "/ttyx/cmge/file/" + file);
        if (body.empty()) reply(404, "text/plain; charset=utf-8", "patch file not found\n");
        else reply(200, "application/octet-stream", body);
      } else if (!file.empty()) {
        reply(404, "text/plain; charset=utf-8", "patch file not found\n");
      } else {
        const auto body = read_file(static_dir + "/patch.xml");
        if (body.empty()) reply(500, "application/xml; charset=utf-8", "patch manifest unavailable\n");
        else reply(200, "application/xml; charset=utf-8", body);
      }
    } else if (path == "/account_server.php" || path == "/loginproxy/auth.php" ||
               path == "/login_query.php") {
      const auto type = query_value(query, "type");
      const auto center = query_value(query, "centerType");
      if (path == "/account_server.php" && (type.empty() || center.empty()))
        reply(400, "text/plain; charset=utf-8", "error=1;\n");
      else
        reply(501, "text/plain; charset=utf-8",
              "error=2;return_msg=authentication and game gateway are not implemented;\n");
    } else {
      reply(404, "text/plain; charset=utf-8", "not found\n");
    }
    close(client);
  }
}
