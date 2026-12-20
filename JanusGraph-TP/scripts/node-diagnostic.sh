#!/usr/bin/env bash
# Read-only; run on each VM as vagrant.
export JAVA_HOME=/usr/lib/jvm/java-11-openjdk-amd64
export HADOOP_CONF_DIR=/opt/hadoop/etc/hadoop
export HBASE_CONF_DIR=/opt/hbase/conf
printf '\n=== %s | %s ===\n' "$(hostname)" "$(date -Is)"
whoami; hostname -I; free -h; df -h / /opt; uptime
printf '\n--- DNS ---\n'; getent hosts master worker1 worker2
printf '\n--- Java and processes ---\n'; "$JAVA_HOME/bin/java" -version; "$JAVA_HOME/bin/jps" -l
printf '\n--- Listening TCP ports ---\n'; ss -lnt | grep -E 'State|:(2181|9000|9870|8088|16000|16010|16020|16030|8182)[[:space:]]' || true
printf '\n--- Services ---\n'; systemctl list-units --all --type=service --no-pager | grep -Ei 'hadoop|hbase|zookeeper|hive|mysql|janusgraph' || true
printf '\n--- Installed paths ---\n'; ls -ld /opt/{hadoop,hbase,zookeeper,janusgraph-tp} 2>/dev/null || true
printf '\n--- HBase configuration ---\n'; cat /opt/hbase/conf/hbase-site.xml 2>/dev/null || true
printf '\n--- Connectivity from this VM ---\n'
for item in master:2181 worker1:2181 worker2:2181 master:9000 master:16000 worker1:16000 worker1:16020 worker2:16020; do
  host=${item%:*}; port=${item#*:}
  if timeout 3 bash -c 'echo > /dev/tcp/$1/$2' _ "$host" "$port" 2>/dev/null; then echo "$item OPEN"; else echo "$item CLOSED/UNREACHABLE"; fi
done
printf '\n--- ZooKeeper status ---\n'
if [[ -x /opt/zookeeper/bin/zkServer.sh ]]; then timeout 12 /opt/zookeeper/bin/zkServer.sh status /etc/zookeeper/zoo.cfg 2>&1 || true; fi
if [[ $(hostname -s) == master ]]; then
  printf '\n--- HDFS report ---\n'; timeout 40 /opt/hadoop/bin/hdfs dfsadmin -report 2>&1 || true
  printf '\n--- HBase version ---\n'; timeout 30 /opt/hbase/bin/hbase version 2>&1 || true
  printf '\n--- HBase status and tables ---\n'; printf "status 'detailed'\nlist\nexit\n" | timeout 90 /opt/hbase/bin/hbase shell -n 2>&1 || true
fi
