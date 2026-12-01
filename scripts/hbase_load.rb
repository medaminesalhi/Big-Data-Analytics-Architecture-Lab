require 'json'

java_import 'org.apache.hadoop.hbase.client.Put'
java_import 'org.apache.hadoop.hbase.util.Bytes'

input_file = 'data/processed/ssh_logs.jsonl'

abort("Missing file: #{input_file}") unless File.file?(input_file)

table_ref = get_table 'ssh_logs'
table = table_ref.table

batch = java.util.ArrayList.new
loaded = 0

begin
  File.foreach(input_file) do |line|
    next if line.strip.empty?

    record = JSON.parse(line)

    key = record.fetch('row_key')
    event = record.fetch('event')
    source = record.fetch('source')

    mutation = Put.new(Bytes.toBytes(key))

    {
      'message' => event.fetch('message'),
      'status' => event.fetch('status'),
      'timestamp' => event.fetch('timestamp'),
      'hostname' => event.fetch('hostname'),
      'pid' => event.fetch('pid'),
      'line_number' => event.fetch('line_number'),
      'repeat_count' => event['repeat_count']
    }.each do |qualifier, value|

      next if value.nil?

      mutation.addColumn(
        Bytes.toBytes('event'),
        Bytes.toBytes(qualifier),
        Bytes.toBytes(value.to_s)
      )
    end

    {
      'ip' => source['ip'],
      'user' => source['user']
    }.each do |qualifier, value|

      next if value.nil?

      mutation.addColumn(
        Bytes.toBytes('source'),
        Bytes.toBytes(qualifier),
        Bytes.toBytes(value.to_s)
      )
    end

    batch.add(mutation)

    if batch.size >= 100
      table.put(batch)
      loaded += batch.size
      batch.clear
      puts "Imported #{loaded} records"
    end
  end

  if batch.size > 0
    table.put(batch)
    loaded += batch.size
    batch.clear
  end

  puts "IMPORT COMPLETE: #{loaded} records written"

ensure
  table_ref.close
end

raise "Expected 2000, got #{loaded}" unless loaded == 2000
