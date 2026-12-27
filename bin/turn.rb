# frozen_string_literal: true

module SinFlowTurn
  MANY = 10
  LIGHT = %w[--help -h --version -v --init --dry-run --bisect --only-failures --next-failure -n].freeze
  VALUED = %w[-e --example -E --example-matches -t --tag -f --format -o --out -r --require -I -P --pattern --exclude-pattern
              --seed --order -O --options --default-path --failure-exit-code -j --drb-port -n --name].freeze

  def self.size_of(path)
    return 1 unless File.directory?(path)

    Dir.glob("#{path}/**/*_{spec,test}.rb").length
  end

  def self.many?(args)
    named = false
    count = 0
    skip = false
    args.each do |arg|
      if skip
        skip = false
      elsif arg.start_with?('-')
        skip = VALUED.include?(arg)
      else
        named = true
        count += size_of(arg)
      end
    end
    !named || count > MANY
  end

  def self.kind
    args = ARGV.dup
    tool = File.basename($PROGRAM_NAME.to_s, '.rb')
    tool = File.basename(args.shift.to_s) if tool == 'ruby_executable_hooks'
    if tool == 'bundle'
      return unless args.shift == 'exec'

      tool = File.basename(args.shift.to_s, '.rb')
    end
    case tool
    when 'rspec' then 'test' if (args & LIGHT).empty? && many?(args)
    when 'parallel_rspec', 'parallel_test', 'parallel-rspec', 'turbo_tests' then 'test' if (args & %w[--help -h --version -v]).empty?
    when 'rake_test_loader' then 'test' if many?(args)
    when 'rails', 'rake'
      case args.first
      when 'assets:precompile' then 'build'
      when 'test', 'test:all', 'test:system' then 'test' if tool == 'rails' && many?(args.drop(1))
      end
    end
  end

  def self.take
    return if ENV['FLOW_GATE_TURN']

    kind = self.kind
    return unless kind

    system('perl', File.expand_path('turn.pl', File.dirname(__FILE__)), Process.pid.to_s, kind, Dir.pwd, in: File::NULL, out: File::NULL)
    ENV['FLOW_GATE_TURN'] = kind
  rescue StandardError
    nil
  end
end

SinFlowTurn.take