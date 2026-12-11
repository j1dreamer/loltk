FROM alpine:3.21 AS build
RUN apk add --no-cache g++ musl-dev
WORKDIR /src
COPY native-prototype/main.cpp ./main.cpp
RUN g++ -std=c++20 -O2 -Wall -Wextra -Wpedantic -pthread main.cpp -o route-api

FROM alpine:3.21
RUN apk add --no-cache libstdc++ \
    && adduser -D -H -s /sbin/nologin routeapi
WORKDIR /app
COPY --from=build /src/route-api /usr/local/bin/route-api
COPY native-prototype/www /app/www
USER routeapi
EXPOSE 8080
CMD ["/usr/local/bin/route-api"]
