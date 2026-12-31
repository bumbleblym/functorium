// lucide-static 1.94.0, icons/*.svg. See THIRD_PARTY_NOTICES.txt.
// Only the SVG children are inlined. The wrapper sets size and stroke.
const icons={
 cube:'<path d="M21 8a2 2 0 0 0-1-1.73l-7-4a2 2 0 0 0-2 0l-7 4A2 2 0 0 0 3 8v8a2 2 0 0 0 1 1.73l7 4a2 2 0 0 0 2 0l7-4A2 2 0 0 0 21 16Z" /><path d="m3.3 7 8.7 5 8.7-5" /><path d="M12 22V12" />', // box
 filter:'<path d="M10 5H3" /><path d="M12 19H3" /><path d="M14 3v4" /><path d="M16 17v4" /><path d="M21 12h-9" /><path d="M21 19h-5" /><path d="M21 5h-7" /><path d="M8 10v4" /><path d="M8 12H3" />', // sliders-horizontal
 // A star rising over the horizon, drawn for Functorium.
 frontier:'<path d="M2 18Q12 14 22 18M6 21h12"/><path d="M12 2Q13 7 18 8Q13 9 12 14Q11 9 6 8Q11 7 12 2Z"/>',
 // Orion’s belt, drawn for Functorium.
 orion:'<path d="M6.12 16.41 10 13.5m4-3 3.88-2.91"/><circle cx="4" cy="18" r="2.65"/><circle cx="12" cy="12" r="2.5"/><circle cx="20" cy="6" r="2.65"/>',
 compare:'<rect width="18" height="18" x="3" y="3" rx="2" /><path d="M12 3v18" />', // columns-2
 search:'<path d="m21 21-4.34-4.34" /><circle cx="11" cy="11" r="8" />', // search
 sun:'<circle cx="12" cy="12" r="4" /><path d="M12 2v2" /><path d="M12 20v2" /><path d="m4.93 4.93 1.41 1.41" /><path d="m17.66 17.66 1.41 1.41" /><path d="M2 12h2" /><path d="M20 12h2" /><path d="m6.34 17.66-1.41 1.41" /><path d="m19.07 4.93-1.41 1.41" />', // sun
 moon:'<path d="M20.985 12.486a9 9 0 1 1-9.473-9.472c.405-.022.617.46.402.803a6 6 0 0 0 8.268 8.268c.344-.215.825-.004.803.401" />', // moon
 book:'<path d="M12 5v16" /><path d="M20.001 19A2 2 0 0 0 22 17V5a2 2 0 0 0-1.999-2L16 3.002A5 5 0 0 0 12 5a5 5 0 0 0-4-2H4a2 2 0 0 0-2 2v12a2 2 0 0 0 1.999 2H8a5 5 0 0 1 4 2 5 5 0 0 1 4-2z" />', // book-open
 layers:'<path d="M12.83 2.18a2 2 0 0 0-1.66 0L2.6 6.08a1 1 0 0 0 0 1.83l8.58 3.91a2 2 0 0 0 1.66 0l8.58-3.9a1 1 0 0 0 0-1.83z" /><path d="M2 12a1 1 0 0 0 .58.91l8.6 3.91a2 2 0 0 0 1.65 0l8.58-3.9A1 1 0 0 0 22 12" /><path d="M2 17a1 1 0 0 0 .58.91l8.6 3.91a2 2 0 0 0 1.65 0l8.58-3.9A1 1 0 0 0 22 17" />', // layers
 down:'<path d="m6 9 6 6 6-6" />', // chevron-down
 minus:'<path d="M5 12h14" />', // minus
 plus:'<path d="M5 12h14" /><path d="M12 5v14" />', // plus
 fit:'<path d="M8 3H5a2 2 0 0 0-2 2v3" /><path d="M21 8V5a2 2 0 0 0-2-2h-3" /><path d="M3 16v3a2 2 0 0 0 2 2h3" /><path d="M16 21h3a2 2 0 0 0 2-2v-3" />', // maximize
 external:'<path d="M15 3h6v6" /><path d="M10 14 21 3" /><path d="M18 13v6a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2h6" />', // external-link
 check:'<path d="M20 6 9 17l-5-5" />', // check
 close:'<path d="M18 6 6 18" /><path d="m6 6 12 12" />', // x
 code:'<path d="m18 16 4-4-4-4" /><path d="m6 8-4 4 4 4" /><path d="m14.5 4-5 16" />', // code-xml
 laws:'<path d="M12 3v18" /><path d="m19 8 3 8a5 5 0 0 1-6 0zV7" /><path d="M3 7h1a17 17 0 0 0 8-2 17 17 0 0 0 8 2h1" /><path d="m5 8 3 8a5 5 0 0 1-6 0zV7" /><path d="M7 21h10" />', // scale
 terminal:'<path d="m7 11 2-2-2-2" /><path d="M11 13h4" /><rect width="18" height="18" x="3" y="3" rx="2" ry="2" />', // square-terminal
 copy:'<rect width="14" height="14" x="8" y="8" rx="2" ry="2" /><path d="M4 16c-1.1 0-2-.9-2-2V4c0-1.1.9-2 2-2h10c1.1 0 2 .9 2 2" />', // copy
 swap:'<path d="m16 3 4 4-4 4" /><path d="M20 7H4" /><path d="m8 21-4-4 4-4" /><path d="M4 17h16" />', // arrow-right-left
};
icons.nested=icons.cube+'<g transform="translate(6 6) scale(.5)" stroke-width="3">'+icons.cube+'</g>';
// Original paths for Functorium controls, in the same 24-unit grid.
Object.assign(icons,{
 // A legend pairs a sample of each shape with its meaning.
 legend:'<circle cx="5" cy="5" r="2"/><path d="M10 5h11M10 12h8M10 19h11M5 9.5l2.5 4.5h-5z"/><rect x="3" y="17" width="4" height="4" rx=".5"/>',
 reset:'<path d="M4 4v6h6M4.4 9.5a8 8 0 1 1 0 5"/>',
 Tensor:'<circle cx="12" cy="12" r="9"/><path d="M5.64 5.64 18.36 18.36M5.64 18.36 18.36 5.64"/>',
 Operational:'<path d="M20 5C19 2 14 2 13 6L9 18C8 21 5 22 3 19M6 10h12"/>',
 Categorical:'<path d="M4 4h15m-3-3 3 3-3 3M20 9v11m-3-3 3 3 3-3M4 8l11 11m-5 0h5v-5"/>',
 Covariant:'<path d="M3 7h18l-3-3m3 3-3 3M3 17h18l-3-3m3 3-3 3"/>',
 Contravariant:'<path d="M3 7h18l-3-3m3 3-3 3M21 17H3l3-3m-3 3 3 3"/>',
 Lax:'<path d="M2 12h8L6 8m4 4-4 4m16-4h-8l4-4m-4 4 4 4"/>',
 Oplax:'<path d="M10 12H2l4-4m-4 4 4 4m8-4h8l-4-4m4 4-4 4"/>',
 Id:'<path d="M3 12h18l-5-5m5 5-5 5"/>',
 Dual:'<path d="M21 12H3l5-5m-5 5 5 5"/>',
 Sum:icons.plus,Product:icons.close
})
export const icon = k => '<svg class="ic" aria-hidden="true" viewBox="0 0 24 24">'+icons[k]+'</svg>';
