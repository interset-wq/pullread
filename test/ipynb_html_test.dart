import 'package:flutter_test/flutter_test.dart';
import 'package:pullread/src/notes/html_safe_markdown.dart';

void main() {
  test('returns null for empty or purely interactive HTML', () {
    expect(htmlOutputToMarkdown(''), isNull);
    expect(htmlOutputToMarkdown('<div>interactive</div>'), isNull);
    expect(
      htmlOutputToMarkdown('<script>alert(1)</script><div>x</div>'),
      isNull,
    );
    expect(htmlOutputToMarkdown('<span>only span</span>'), isNull);
  });

  test('converts semantic tags to safe Markdown', () {
    final md = htmlOutputToMarkdown('''
      <style>.x { color: red; }</style>
      <h2>Results &amp; notes</h2>
      <p>A <strong>bold</strong> and <em>italic</em> value with
      <code>a &lt; b</code> and <a href="https://example.com/a(b)">docs</a>.</p>
      <ul><li>first</li><li>second<br>line</li></ul>
      <ol><li>one</li><li>two <b>bold</b></li></ol>
      <blockquote><p>quoted</p></blockquote>
      <pre><code>print("hi")
&lt;/script&gt;</code></pre>
    ''');
    expect(md, isNotNull);
    expect(md, contains('## Results & notes'));
    expect(md, contains('**bold**'));
    expect(md, contains('*italic*'));
    expect(md, contains('`a < b`'));
    expect(md, contains('[docs](https://example.com/a%28b%29)'));
    expect(md, contains('- first'));
    expect(md, contains('- second  \n  line'));
    expect(md, contains('1. one'));
    expect(md, contains('2. two **bold**'));
    expect(md, contains('> quoted'));
    expect(md, contains('```\nprint("hi")\n</script>\n```'));
    expect(md, isNot(contains('color: red')));
  });

  test('strips scripts/iframes and unsafe URLs, escapes Markdown', () {
    final md = htmlOutputToMarkdown('''
      <h3>Safe</h3>
      <p><a href="javascript:alert(1)">click</a>
      <a href="data:text/html,hi">data</a>
      <a href="mailto:me@example.com">mail</a>
      *not italic* # hash &lt;tag&gt;</p>
      <iframe src="https://example.com"></iframe>
      <script>alert(1)</script>
    ''');
    expect(md, isNotNull);
    expect(md, contains('### Safe'));
    expect(md, contains('click'));
    expect(md, isNot(contains('javascript:')));
    expect(md, isNot(contains('data:text')));
    expect(md, contains('[mail](mailto:me@example.com)'));
    expect(md, contains(r'\*not italic\* \# hash \<tag\>'));
    expect(md, isNot(contains('alert')));
    expect(md, isNot(contains('iframe')));
  });

  test('drops img tags and unsupported wrappers but keeps semantic children', () {
    final md = htmlOutputToMarkdown(
      '<div><p>hello <img src="https://example.com/a.png" alt="pic"></p></div>',
    );
    expect(md, 'hello');
  });
}
