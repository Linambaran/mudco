-- PEMILIK can upload images to their assigned outlet folder
CREATE POLICY "pemilik_upload_menu_images"
ON storage.objects
FOR INSERT
TO authenticated
WITH CHECK (
  bucket_id = 'menu-images'
  AND app_role() = 'PEMILIK'
  AND (storage.foldername(name))[1] = app_outlet()::text
);

-- PEMILIK can delete their outlet's images
CREATE POLICY "pemilik_delete_menu_images"
ON storage.objects
FOR DELETE
TO authenticated
USING (
  bucket_id = 'menu-images'
  AND app_role() = 'PEMILIK'
  AND (storage.foldername(name))[1] = app_outlet()::text
);