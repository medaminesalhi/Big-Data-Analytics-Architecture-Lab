puts "\n=== Q1 - COUNT ALL LOG ENTRIES ==="
count 'ssh_logs', INTERVAL => 10000

puts "\n=== Q2 - GET ALL COLUMNS OF ONE ROW ==="
get 'ssh_logs', '1210072752_000035'

puts "\n=== Q3 - SUCCESSFUL LOGINS ==="
count 'ssh_logs', FILTER =>
  "SingleColumnValueFilter('event','status',=,'binary:SUCCESS',true,true)"

scan 'ssh_logs', {
  FILTER => "SingleColumnValueFilter('event','status',=,'binary:SUCCESS',true,true)",
  COLUMNS => ['event:status','source:ip','source:user'],
  LIMIT => 5
}

puts "\n=== Q4 - WRONG PASSWORD FAILURES ==="
count 'ssh_logs', FILTER =>
  "SingleColumnValueFilter('event','status',=,'binary:FAILED_PASSWORD',true,true)"

puts "\n=== Q5 - IP 187.141.143.180 ==="
count 'ssh_logs', FILTER =>
  "SingleColumnValueFilter('source','ip',=,'binary:187.141.143.180',true,true)"

puts "\n=== Q7 - GUEST USERNAME ==="
count 'ssh_logs', FILTER =>
  "SingleColumnValueFilter('source','user',=,'binary:guest',true,true)"

puts "\n=== Q8 - JMZHU SESSION OPENINGS ==="
count 'ssh_logs', FILTER =>
  "SingleColumnValueFilter('source','user',=,'binary:jmzhu',true,true) AND SingleColumnValueFilter('event','status',=,'binary:SESSION_OPENED',true,true)"

puts "\n=== Q9 - COMPLETE JMZHU HISTORY ==="
count 'ssh_logs', FILTER =>
  "SingleColumnValueFilter('source','user',=,'binary:jmzhu',true,true)"

puts "\n=== Q10 - EVENTS DURING HOUR 09 ==="
count 'ssh_logs',
  STARTROW => '1210090000',
  STOPROW => '1210100000'

puts "\n=== Q11 - EVENTS DURING MINUTE 09:32 ==="
count 'ssh_logs',
  STARTROW => '1210093200',
  STOPROW => '1210093300'

puts "\n=== Q12 - SUCCESSFUL LOGINS 09:30 TO 09:40 ==="
count 'ssh_logs',
  STARTROW => '1210093000',
  STOPROW => '1210094000',
  FILTER => "SingleColumnValueFilter('event','status',=,'binary:SUCCESS',true,true)"

puts "\n=== Q13 - FAILED ROOT LOGINS FROM 112.95.230.3 ==="
count 'ssh_logs', FILTER =>
  "SingleColumnValueFilter('event','status',=,'binary:FAILED_PASSWORD',true,true) AND SingleColumnValueFilter('source','user',=,'binary:root',true,true) AND SingleColumnValueFilter('source','ip',=,'binary:112.95.230.3',true,true)"
