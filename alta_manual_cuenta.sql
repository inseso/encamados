-- Alta manual (alternativa sin la función): ejecutar en SQL Editor DESPUÉS de crear el usuario
-- en Authentication → Users → Add user → Create new user (marcar «Auto Confirm User»).
update public.perfiles
   set nombre = 'Sergio Mba Nsue Nfumu', rol = 'tecnico', activo = true
 where email = 'sergio.nfumu@inseso.org';
select id, nombre, email, rol, activo from public.perfiles where email = 'sergio.nfumu@inseso.org';
