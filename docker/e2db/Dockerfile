ARG APP_IMAGE=everything2/e2app

# What sqitch reaches the database with. Its packages can't be installed beside mysql-server (their configuration
# files conflict), so only its files are taken.
FROM ubuntu:26.04 AS sqitch-driver
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends libdbd-mariadb-perl \
 && mkdir /driver && dpkg -L libdbd-mariadb-perl libmariadb3 | grep '^/usr/lib/' | while read -r f; do [ -d "$f" ] || cp -a --parents "$f" /driver; done

FROM ${APP_IMAGE}
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y mysql-server sqitch
COPY --from=sqitch-driver /driver/ /
RUN ldconfig && perl -MDBD::MariaDB -e1
RUN mkdir -p /var/run/mysqld 
RUN chown mysql:mysql /var/run/mysqld
COPY docker/e2db/mysqld_dev_wrapper.sh /var/everything
# What the database is made from, as it is now: the app image can be older
RUN rm -rf /var/everything/db
COPY db/ /var/everything/db/
COPY tools/ /var/everything/tools/
# Last by name, so it's read last
COPY --chmod=644 docker/e2db/zz-dev.cnf /etc/mysql/mysql.conf.d/
RUN chmod +x /var/everything/mysqld_dev_wrapper.sh

EXPOSE 3306
CMD ["/var/everything/mysqld_dev_wrapper.sh"]
