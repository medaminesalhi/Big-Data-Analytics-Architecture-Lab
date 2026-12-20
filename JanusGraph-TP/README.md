# TP JanusGraph sur HBase distribué

Extension autonome du dépôt Big-Data-Analytics-Architecture-Lab, à déposer dans `~/cluster-ansible/JanusGraph-TP` sur la VM master. Aucun changement sur worker1/worker2, aucun formatage HDFS, aucun redéploiement Hadoop, HBase, ZooKeeper ou Hive. Le service JanusGraph seul est installé et redémarré.

## Topologie prévue

| VM | IP | Rôle |
|---|---|---|
| master | 192.168.56.10 | NameNode, HMaster, ZooKeeper + JanusGraph / Gremlin Server |
| worker1 | 192.168.56.11 | DataNode, RegionServer, HMaster de secours, ZooKeeper |
| worker2 | 192.168.56.12 | DataNode, RegionServer, ZooKeeper |

HBase 2.5.16, Hadoop 3.4.3, ZooKeeper 3.8.7 et Java 11 sont les versions déclarées dans le dépôt (à confirmer par diagnostic). JanusGraph 1.0.1 est choisi pour sa matrice HBase 2.5.x ; la version HBase précisément testée par JanusGraph est 2.5.8. L'intégration réelle 2.5.16 doit être validée sur les VM. Il ne s'agit pas d'un déploiement de production.

## 1. Transfert et diagnostic

Depuis le PC hôte, dans le dossier contenant le ZIP (adapter le chemin et les options SSH si nécessaire) :

```bash
scp JanusGraph-TP.zip vagrant@192.168.56.10:~/
ssh vagrant@192.168.56.10
```

Sur master, en utilisateur vagrant (si unzip absent : `sudo apt-get install unzip`) :

```bash
cd ~/cluster-ansible
unzip ~/JanusGraph-TP.zip
cd JanusGraph-TP
chmod +x lab scripts/*.sh
./lab diagnose
```

Le diagnostic est en lecture seule. Il utilise la clé SSH existante `~/.ssh/id_rsa` de master vers les workers et les entrées known_hosts déjà approuvées ; il ne désactive pas la vérification SSH. En cas d'échec SSH, vérifier la clé et les empreintes des VM. Envoyer `evidence/diagnostic-*.txt` pour analyse (pas de clé privée, pas de fichiers Vault). Le rapport peut contenir des noms internes et des adresses privées.

## 2. Installation

Seulement si HDFS, ZooKeeper et HBase sont opérationnels :

```bash
./lab install
```

Le précontrôle vérifie la configuration HBase réelle, DNS, ports, mémoire, espace disque et présence d'au moins deux RegionServers. Le ZIP officiel JanusGraph est téléchargé automatiquement (Internet nécessaire). Pour une VM hors ligne, télécharger au préalable `janusgraph-1.0.1.zip` depuis la release officielle et le copier dans `cache/` sous ce nom ; curl et unzip doivent être disponibles. La somme SHA256 est affichée pour traçabilité, mais n'est pas une vérification de signature éditeur. Ne jamais utiliser une archive non fiable. Installation dans `/opt/janusgraph-tp-1.0.1`, lien `/opt/janusgraph-tp`, configuration `/etc/janusgraph-tp`, service `janusgraph-tp.service`. Une configuration précédente est sauvegardée avant remplacement. Ne pas lancer les playbooks Hadoop initiaux pour réparer un problème.

Le service écoute sur `127.0.0.1:8182` uniquement (pas d'authentification ni TLS : réservé à ce TP). Le heap est plafonné à 768 Mio ; prévoir au moins 1100 Mio disponibles au lancement, en plus des autres services. Ne pas exposer Gremlin sur Internet. Le démarrage automatique au boot n'est pas activé : démarrer le cluster HBase avant `./lab start`.

## 3. Démonstration fonctionnelle

```bash
./lab test
./lab persistence
./lab evidence
```

`test` crée un petit graphe pédagogique dans la table dédiée `janusgraph_tp`, sans effacer de données. Réexécutable séquentiellement sur une table dédiée à ce TP. Si la table existe déjà avec d'autres données, les assertions globales peuvent échouer : ne pas la supprimer sans vérification. Les résultats attendus, non des résultats observés ici : 5 sommets, 6 arêtes, Alice étudie hbase et janusgraph, Carol est accessible depuis Alice en deux sauts `knows`. `persistence` redémarre uniquement JanusGraph et vérifie les mêmes données sans les recréer. `evidence` collecte la configuration réellement utilisée, le statut, les logs et les résultats dans une archive `.tar.gz`. En cas de problème, transmettre le journal de la commande en échec.

### Graphe

```mermaid
flowchart LR
 Alice -->|knows| Bob
 Bob -->|knows| Carol
 Alice -->|studies| HBase
 Alice -->|studies| JanusGraph
 Bob -->|studies| HBase
 Carol -->|studies| JanusGraph
```

### Requêtes manuelles sur master

```bash
./lab query "g.V().valueMap(true).toList()"
./lab query "g.E().count()"
./lab query "g.V().has('tp_id','alice').out('studies').values('tp_id').toList()"
```

Ou Gremlin Console (WebSocket, même serveur) :

```bash
cd /opt/janusgraph-tp
JAVA_HOME=/usr/lib/jvm/java-11-openjdk-amd64 bin/gremlin.sh
```

Dans la console :

```text
:remote connect tinkerpop.server conf/remote.yaml
:remote console
g.V().count()
g.E().count()
g.V().has('tp_id','alice').out('studies').values('tp_id')
:exit
```

Si le fichier remote.yaml d'origine diffère, utiliser celui fourni dans `config/remote.yaml` via son chemin absolu. La méthode HTTP `./lab query` ne nécessite pas de JVM cliente supplémentaire.

## 4. Captures réelles à joindre

1. Sur master, `./lab diagnose` (extraits des processus et des deux RegionServers).
2. Navigateur du PC : `http://192.168.56.10:16010` (HMaster actif ; si basculement, `http://192.168.56.11:16010`). Montrer Live Region Servers.
3. `cat /etc/janusgraph-tp/janusgraph.properties` puis `cat /etc/janusgraph-tp/server.yaml`.
4. `systemctl --no-pager status janusgraph-tp` puis `ss -lnt | grep 8182`.
5. `./lab test` (résultats Gremlin, describe et scan HBase).
6. `./lab persistence` (avant/après redémarrage).
7. Optionnel : `http://192.168.56.10:9870` (HDFS) et UI RegionServers `http://192.168.56.11:16030`, `http://192.168.56.12:16030`.

Si le navigateur ne peut joindre les IP, vérifier le réseau privé VirtualBox ; les preuves terminal restent utiles. Faire des captures réelles, ne pas utiliser des résultats attendus comme résultats obtenus. Le modèle du rapport se trouve dans `report/rapport.md`.

## 5. Dépannage

- `./lab logs` : erreurs du serveur ; `./lab diagnose` : état des trois VM.
- Précontrôle HBase en échec : résoudre la panne du service existant (ne pas reformater ni supprimer /hbase). Si un port ou znode diffère du dépôt, adapter le précontrôle et la configuration JanusGraph après vérification.
- Port 8182 occupé : identifier le processus avant toute action ; ne pas le tuer arbitrairement.
- `OutOfMemoryError` : ajuster la RAM de master puis `config/jvm.options` et relancer l'installation ; surveiller la mémoire.
- Déconnexion ZooKeeper : vérifier le quorum et la résolution de master/worker1/worker2.
- Arrêt : `./lab stop` (conserve HBase et le graphe). Redémarrage : `./lab start`.

## Sources

- Dépôt : https://github.com/medaminesalhi/Big-Data-Analytics-Architecture-Lab
- HBase backend : https://docs.janusgraph.org/v1.0/storage-backend/hbase/
- Matrice : https://docs.janusgraph.org/v1.0/changelog/
- Distribution : https://github.com/JanusGraph/janusgraph/releases/tag/v1.0.1
- Serveur : https://docs.janusgraph.org/v1.0/basics/server/

Les scripts sont vérifiés statiquement ; aucun accès aux VM depuis l'environnement de génération. Il faut exécuter les tests pour confirmer le fonctionnement.
