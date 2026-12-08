import sourceTest from 'node:test';
export function test(name,options,callback) {
  const fn = typeof options === 'function' ? options : callback;
  const opts = typeof options === 'function' ? {} : options;
  const source=globalThis.__servicesRegisteringSource;
  return sourceTest(name,opts,async context => {
    const start=performance.now();
    process.stderr.write('TEST_START '+name+' elapsed='+String(start-globalThis.__servicesStartedAt)+'\n');
    globalThis.__servicesTest = name;
    try {
      const value = await fn(context);
      globalThis.__servicesStats.passed++;
      globalThis.__servicesStats.tests.push({source,name,status:'passed',milliseconds:performance.now()-start});
      process.stderr.write('TEST_END passed '+name+' ms='+String(performance.now()-start)+'\n');
      return value;
    } catch(error) {
      globalThis.__servicesStats.failed++;
      globalThis.__servicesStats.tests.push({source,name,status:'failed',error:String(error.message)});
      process.stderr.write('TEST_END failed '+name+' '+String(error.message)+'\n');
      throw error;
    }
    finally { globalThis.__servicesTest = ''; }
  });
}
export default test;
