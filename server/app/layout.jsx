import './style.css';
export const metadata={title:'Avenzia Music',description:'Votre univers musical',manifest:'/manifest.webmanifest',appleWebApp:{capable:true,statusBarStyle:'black-translucent'}};
export default function Layout({children}){return <html lang="fr"><body>{children}</body></html>}