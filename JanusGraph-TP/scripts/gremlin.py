#!/usr/bin/env python3
import argparse, json, time, urllib.request, urllib.error, sys
URL='http://127.0.0.1:8182/'
def decode(x):
    if isinstance(x,list): return [decode(a) for a in x]
    if isinstance(x,dict):
        if '@value' in x and '@type' in x:
            typ=x['@type']; val=decode(x['@value'])
            if typ=='g:Map': return {str(val[i]):val[i+1] for i in range(0,len(val),2)}
            return val
        return {k:decode(v) for k,v in x.items()}
    return x

def query(script, quiet=False):
    req=urllib.request.Request(URL, data=json.dumps({'gremlin':script}).encode(), headers={'Content-Type':'application/json','Accept':'application/vnd.gremlin-v3.0+json'},method='POST')
    try:
        with urllib.request.urlopen(req, timeout=70) as res: raw=json.load(res)
    except urllib.error.HTTPError as e: raise RuntimeError(f'HTTP {e.code}: {e.read().decode(errors="replace")}') from e
    code=raw['status']['code']
    if code not in (200,204): raise RuntimeError(raw['status'])
    data=decode(raw['result']['data'])
    if not quiet: print('gremlin> '+script+'\n==> '+json.dumps(data,ensure_ascii=False),flush=True)
    return data

def wait():
    for i in range(72):
        try:
            if query('1+1',True)==[2]: print('Gremlin Server ready'); return
        except Exception as e: print(f'Attempt {i+1}: {e}',flush=True)
        time.sleep(5)
    raise RuntimeError('Gremlin endpoint unavailable')

# Dedicated dataset; no deletes. Sequential use only.
vertices=[('student','alice'),('student','bob'),('student','carol'),('course','hbase'),('course','janusgraph')]
edges=[('alice','bob','knows'),('bob','carol','knows'),('alice','hbase','studies'),('alice','janusgraph','studies'),('bob','hbase','studies'),('carol','janusgraph','studies')]
def seed():
    for label,name in vertices:
        query(f"g.V().has('tp_id','{name}').fold().coalesce(unfold(),addV('{label}').property('tp_id','{name}')).values('tp_id').toList()")
    for src,dst,label in edges:
        query(f"a=g.V().has('tp_id','{src}').next(); b=g.V().has('tp_id','{dst}').next(); if (!g.V(a).outE('{label}').where(inV().has('tp_id','{dst}')).hasNext()) {{ g.V(a).addE('{label}').to(b).iterate() }}; true")

def verify():
    checks=[("g.V().count().next()",[5]),("g.E().count().next()",[6]),("g.V().has('tp_id','alice').out('studies').values('tp_id').order().toList()",['hbase','janusgraph']), ("g.V().has('tp_id','alice').out('knows').out('knows').values('tp_id').toList()",['carol'])]
    for script,expected in checks:
        actual=query(script)
        # Gremlin HTTP returns list results as a flat result sequence or a nested list depending on serializer.
        if actual==[expected]: actual=actual[0]
        if actual!=expected: raise RuntimeError(f'Expected {expected}, got {actual}')
    print('PASS: 5 vertices, 6 edges, relationship traversal, two-hop traversal.')

if __name__=='__main__':
    p=argparse.ArgumentParser(); p.add_argument('action',choices=['wait','seed','verify','query']); p.add_argument('script',nargs='?'); a=p.parse_args()
    try:
        if a.action=='query':
            if not a.script: p.error('query requires a Gremlin expression')
            query(a.script)
        else: globals()[a.action]()
    except Exception as e: print(f'ERROR: {e}',file=sys.stderr); sys.exit(1)
