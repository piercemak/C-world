import { useState } from 'react';
import posts from './posts.json';

const articles = [...posts].sort((a,b) => b.date.localeCompare(a.date));
const date = post => new Date(post.date + 'T00:00:00').toLocaleDateString('en-US', {year:'numeric', month:'long', day:'numeric'});

// The recovered posts use headings, lists, emphasis and links. Keep their text out of raw HTML.
function inline(text, go) {
  return text.split(/(\*\*.+?\*\*|\*[^*]+\*|\[[^\]]+\]\(https?:\/\/[^)]+\))/g).map((part,i) => {
    if (part.startsWith('**')) return <strong key={i}>{part.slice(2,-2)}</strong>;
    if (part.startsWith('*')) return <em key={i}>{part.slice(1,-1)}</em>;
    const link = part.match(/^\[(.+?)\]\((https?:\/\/[^)]+)\)$/);
    if (!link) return part;
    if (link[2] === 'https://perch.study') return <button className="blog-back" key={i} onClick={() => go('Home')}>{link[1]}</button>;
    return <a key={i} href={link[2]} target="_blank" rel="noreferrer">{link[1]}</a>;
  });
}
function blocks(content, go) {
  return content.split(/\n\n+/).map((part,i) => {
    if (part.startsWith('- ')) return <ul key={i}>{part.split('\n').map((line,j) => <li key={j}>{inline(line.slice(2),go)}</li>)}</ul>;
    const heading = part.match(/^(#{1,6}) /);
    const Tag = heading ? 'h' + heading[1].length : 'p';
    return <Tag key={i}>{inline(part.replace(/^#{1,6} /,''),go)}</Tag>;
  });
}
export default function Journal({ go }) {
  const [article,setArticle] = useState(null);
  function open(e, post) {
    e.currentTarget.ownerDocument.defaultView.scrollTo(0,0);
    setArticle(post);
  }
  return <div className="blog"><div className="blog-container">
    {article ? <>
      <button className="blog-back" onClick={e => open(e,null)}>← All posts</button>
      <article className="blog-post">
        <header className="blog-post-header"><time className="blog-post-date">{date(article)}</time>
          <h1 className="blog-post-title">{article.title}</h1><p className="blog-post-blurb">{article.blurb}</p></header>
        <div className="blog-post-content">{blocks(article.content,go)}</div>
        <footer className="blog-post-footer"><button className="blog-back" onClick={e => open(e,null)}>← All posts</button></footer>
      </article>
    </> : <>
      <button className="blog-back" onClick={() => go('Home')}>← Home</button>
      <header className="blog-header"><h1 tabIndex={-1}>From the Canopy</h1>
        <p className="blog-header-subtitle">Tips, updates, and stories from the world of birding.</p></header>
      <div className="blog-list">{articles.map(post => <article key={post.slug} className="blog-card">
        <button className="blog-card-link" onClick={e => open(e,post)}>
          <time className="blog-card-date">{date(post)}</time><h2 className="blog-card-title">{post.title}</h2>
          <p className="blog-card-blurb">{post.blurb}</p><span className="blog-card-read">Read more →</span>
        </button>
      </article>)}</div>
    </>}
  </div></div>;
}
