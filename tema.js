(function(){
  const STORAGE_KEY = "patrimonio_familiar_tema";
  const root = document.documentElement;

  function aplicarTema(tema){
    const escolhido = tema === "light" ? "light" : "dark";
    root.setAttribute("data-theme", escolhido);
    root.style.colorScheme = escolhido;
    try { localStorage.setItem(STORAGE_KEY, escolhido); } catch (_) {}
    const botao = document.getElementById("themeToggle");
    if (botao) {
      const vaiAtivarClaro = escolhido === "dark";
      botao.innerHTML = `<span class="theme-icon" aria-hidden="true">${vaiAtivarClaro ? "☼" : "☾"}</span><span>${vaiAtivarClaro ? "Tema claro" : "Tema escuro"}</span>`;
      botao.setAttribute("aria-label", vaiAtivarClaro ? "Ativar tema claro" : "Ativar tema escuro");
      botao.setAttribute("aria-pressed", String(escolhido === "light"));
      botao.title = vaiAtivarClaro ? "Ativar tema claro" : "Ativar tema escuro";
    }
  }

  let temaSalvo = "dark";
  try {
    const valor = localStorage.getItem(STORAGE_KEY);
    if (valor === "light" || valor === "dark") temaSalvo = valor;
  } catch (_) {}
  aplicarTema(temaSalvo);

  function atualizarSidebarCompacta(){
    const lateral=document.querySelector(".sidebar, .side");
    if(!lateral)return;
    const largura=lateral.getBoundingClientRect().width;
    const fixa=getComputedStyle(lateral).position==="fixed";
    lateral.classList.toggle("theme-rail",fixa&&largura>0&&largura<=90);
  }

  function montarControle(){
    if (document.getElementById("themeToggle")) { atualizarSidebarCompacta(); return; }
    const botao = document.createElement("button");
    botao.id = "themeToggle";
    botao.type = "button";
    botao.className = "theme-toggle";
    botao.addEventListener("click", function(){
      aplicarTema(root.getAttribute("data-theme") === "light" ? "dark" : "light");
    });

    const lateral = document.querySelector(".sidebar, .side");
    if (lateral) {
      const rodape = lateral.querySelector(".sidebar-footer, .side-foot");
      if (rodape) lateral.insertBefore(botao, rodape);
      else lateral.appendChild(botao);
    } else {
      botao.classList.add("theme-toggle-floating");
      document.body.appendChild(botao);
    }
    aplicarTema(root.getAttribute("data-theme"));
    atualizarSidebarCompacta();
    window.addEventListener("resize",atualizarSidebarCompacta,{passive:true});
  }

  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", montarControle, {once:true});
  else montarControle();
})();
