#!/usr/bin/env python3
import socket, sys, xml.etree.ElementTree as ET, pathlib, shutil
p=pathlib.Path('/opt/hbase/conf/hbase-site.xml')
if not p.is_file(): sys.exit('HBase config missing: '+str(p))
props={x.findtext('name','').strip(): x.findtext('value','').strip() for x in ET.parse(p).getroot().findall('property')}
expected={'hbase.cluster.distributed':'true','hbase.rootdir':'hdfs://master:9000/hbase','hbase.zookeeper.property.clientPort':'2181','zookeeper.znode.parent':'/hbase'}
for k,v in expected.items():
    if props.get(k)!=v: sys.exit(f'Config mismatch {k}: {props.get(k)!r}; expected {v!r}. Run diagnostic; do not overwrite HBase.')
if set(props.get('hbase.zookeeper.quorum','').replace(' ','').split(',')) != {'master','worker1','worker2'}: sys.exit('ZooKeeper quorum differs from repository; adapt configuration first.')
for host, ip in [('master','192.168.56.10'),('worker1','192.168.56.11'),('worker2','192.168.56.12')]:
    if socket.gethostbyname(host)!=ip: sys.exit(f'DNS mismatch for {host}; expected {ip}')
    for port in ([2181,9000] if host=='master' else [2181,16020]):
        try:
            with socket.create_connection((host,port),3): print(f'OK {host}:{port}')
        except OSError as e: sys.exit(f'UNREACHABLE {host}:{port}: {e}')
for host in ['master','worker1']:
    try:
        with socket.create_connection((host,16000),3): print(f'OK HMaster {host}'); break
    except OSError: pass
else: sys.exit('No reachable HMaster')
mem=int(next(x.split()[1] for x in open('/proc/meminfo') if x.startswith('MemAvailable:')))//1024
print(f'MemAvailable: {mem} MiB')
if mem < 1100: sys.exit('Less than 1100 MiB available; increase master RAM or stop unused services manually.')
if shutil.disk_usage('/opt').free < 2*1024**3: sys.exit('Need at least 2 GiB free in /opt')
print('Preflight network/config OK; HBase shell health check follows.')
