java_import 'org.apache.hadoop.hbase.client.Scan'
java_import 'org.apache.hadoop.hbase.util.Bytes'

require 'fileutils'

TABLE = 'ssh_logs'
REPORT = 'reports/hbase_analytics_results.txt'

FileUtils.mkdir_p('reports')

ref = get_table TABLE
table = ref.table

scan_obj = Scan.new
scan_obj.setCaching(200)

scanner = table.getScanner(scan_obj)
records = []

def cell(result, family, qualifier)
  raw = result.getValue(
    Bytes.toBytes(family),
    Bytes.toBytes(qualifier)
  )

  raw.nil? ? nil : Bytes.toString(raw)
end

begin
  iterator = scanner.iterator

  while iterator.hasNext
    result = iterator.next

    records << {
      :key => Bytes.toString(result.getRow),
      :time => cell(result, 'event', 'timestamp'),
      :message => cell(result, 'event', 'message'),
      :status => cell(result, 'event', 'status'),
      :ip => cell(result, 'source', 'ip'),
      :user => cell(result, 'source', 'user'),
      :repeat => cell(result, 'event', 'repeat_count')
    }
  end

ensure
  scanner.close
  ref.close
end

if records.size != 2000
  abort("ERROR: HBase has #{records.size} rows; expected 2000")
end

def section(out, number, question, matches, max_print = 12)
  out.puts "\n#{'=' * 68}"
  out.puts "Q#{number}: #{question}"
  out.puts "COUNT: #{matches.size}"

  matches.first(max_print).each do |r|
    out.puts(
      "#{r[:key]} | #{r[:time]} | #{r[:status]} | " \
      "user=#{r[:user] || '-'} | ip=#{r[:ip] || '-'}"
    )

    out.puts "  #{r[:message]}"
  end

  if matches.size > max_print
    out.puts "... #{matches.size - max_print} additional matches"
  end

  puts "Q#{number}: #{question} => #{matches.size} records"
end

File.open(REPORT, 'w') do |out|

  out.puts "HBASE SSH ANALYTICS"
  out.puts "Records read from HBase: #{records.size}"

  # Q1: All log entries
  section(out, 1, "All log entries", records, 3)

  # Q2: Retrieve all columns for a particular Row Key
  section(
    out, 2, "Specific Row Key",
    records.select { |r| r[:key] == '1210072752_000035' }
  )

  # Q3: Successful logins
  section(
    out, 3, "Successful logins",
    records.select { |r| r[:status] == 'SUCCESS' }
  )

  # Q4: Wrong password failures
  section(
    out, 4, "Failed password log entries",
    records.select { |r| r[:status] == 'FAILED_PASSWORD' },
    15
  )

  # Q5: IP 187.141.143.180
  section(
    out, 5, "Events from IP 187.141.143.180",
    records.select { |r| r[:ip] == '187.141.143.180' },
    15
  )

  # Q6: Detect brute-force candidates targeting root
  failures = records.select do |r|
    r[:user] == 'root' &&
    r[:status] == 'FAILED_PASSWORD' &&
    !r[:ip].nil?
  end

  groups = Hash.new do |hash, key|
    hash[key] = { :rows => 0, :attempts => 0 }
  end

  failures.each do |r|
    key = r[:key]

    # MMDDHH + 5-minute bucket
    window = (
      key[0, 6] +
      '%02d' % ((key[6, 2].to_i / 5) * 5)
    )

    group = [r[:ip], window]

    groups[group][:rows] += 1

    repetitions = r[:repeat] ? r[:repeat].to_i : 1
    groups[group][:attempts] += repetitions
  end

  suspicious = groups.select do |_, counts|
    counts[:attempts] >= 5
  end

  suspicious = suspicious.sort_by do |_, counts|
    -counts[:attempts]
  end

  out.puts "\n#{'=' * 68}"
  out.puts "Q6: Brute-force candidates targeting root"
  out.puts "Rule: >= 5 failed attempts per IP in a 5-minute bucket"
  out.puts "Suspicious IP/time-window pairs: #{suspicious.size}"

  suspicious.each do |(ip, window), counts|
    out.puts(
      "#{ip} | MMDDHHMM=#{window} | " \
      "log_rows=#{counts[:rows]} | " \
      "attempts=#{counts[:attempts]}"
    )
  end

  puts "Q6: Brute-force candidates => #{suspicious.size} windows"

  # Q7: Attempts associated with username guest
  section(
    out, 7, "Events associated with guest",
    records.select { |r| r[:user] == 'guest' }
  )

  # Q8: Session openings for jmzhu
  section(
    out, 8, "Session openings for jmzhu",
    records.select do |r|
      r[:user] == 'jmzhu' && r[:status] == 'SESSION_OPENED'
    end
  )

  # Q9: Entire user history for jmzhu
  section(
    out, 9, "Complete history for jmzhu",
    records.select { |r| r[:user] == 'jmzhu' }
  )

  # Q10: All events in hour 09
  section(
    out, 10, "Events Dec 10 09:00-09:59",
    records.select do |r|
      r[:time] && r[:time].start_with?('Dec 10 09:')
    end,
    10
  )

  # Q11: All events in minute 09:32
  section(
    out, 11, "Events Dec 10 09:32",
    records.select do |r|
      r[:time] && r[:time].start_with?('Dec 10 09:32:')
    end,
    15
  )

  # Q12: Successful logins from 09:30 to 09:40
  section(
    out, 12, "Successful logins 09:30-09:40",
    records.select do |r|
      r[:status] == 'SUCCESS' &&
      r[:key] >= '1210093000' &&
      r[:key] < '1210094000'
    end
  )

  # Q13: Failed root logins from 112.95.230.3
  section(
    out, 13, "Failed root logins from 112.95.230.3",
    records.select do |r|
      r[:status] == 'FAILED_PASSWORD' &&
      r[:user] == 'root' &&
      r[:ip] == '112.95.230.3'
    end,
    20
  )

end

puts "\nAll 13 analyses completed."
puts "Full report: #{REPORT}"
